package app.dockstation;

import android.content.Context;
import android.media.AudioAttributes;
import android.media.AudioDeviceInfo;
import android.media.AudioFormat;
import android.media.AudioManager;
import android.media.AudioTrack;
import android.util.Log;

import java.io.IOException;
import java.io.InputStream;
import java.net.InetSocketAddress;
import java.net.Socket;
import java.net.SocketTimeoutException;

/**
 * Plays Linux's "Phone speaker" output on the phone's built-in speaker.
 *
 * Android sends all app audio to its current output (the monitor when one is connected), and
 * Termux's audio modules cannot pick a device. So PulseAudio has a "Phone speaker" sink whose
 * sound is streamed as raw PCM (s16le, 48 kHz, stereo) on 127.0.0.1:47812; this plays it with an
 * AudioTrack whose preferred device is the built-in speaker. Plays only while sound arrives.
 */
final class AudioBridge {
    static final int PORT = 47812;
    private static final int RATE = 48000;
    private static final long PAUSE_AFTER_SILENCE_MS = 2000;

    private final Context context;
    private Thread thread;
    private volatile int generation;   // a Loop stops as soon as it is not the current one
    private volatile boolean running = true;
    volatile boolean connected;
    volatile boolean playing;
    volatile String stage = "starting";   // for "status": where the player is
    volatile String lastError = "-";
    volatile int attempts;
    volatile long stageSince = System.currentTimeMillis();
    /** Last turn of the pump loop: at least every 0.5 s (read timeout) unless something blocks. */
    volatile long pumpBeat = System.currentTimeMillis();

    AudioBridge(Context context) {
        this.context = context.getApplicationContext();
        restart();
    }

    /** Start a fresh player thread; an old one (possibly stuck in Android audio calls) is abandoned. */
    synchronized void restart() {
        int gen = ++generation;
        connected = false;
        playing = false;
        thread = new Thread(new Loop(this, context, gen), "dockstation-audio-" + gen);
        thread.setDaemon(true);
        thread.start();
    }

    /** After a monitor (re)connects: if the player is not connected, start a fresh one. */
    void kick() {
        if (!connected) restart();
    }

    /** Restart if the player has been stuck in an Android audio call (or socket close) too long. */
    void restartIfStuck(long ms) {
        String st = stage;
        boolean blocking = "release-track".equals(st) || "new-track".equals(st) || "close-socket".equals(st);
        // Also a pump that stopped turning: seen hanging for 12 minutes in a blocked AudioTrack
        // write after the app was reinstalled, while PulseAudio had long closed the connection.
        boolean pumpHung = "pump".equals(st) && System.currentTimeMillis() - pumpBeat > ms;
        if ((blocking && System.currentTimeMillis() - stageSince > ms) || pumpHung) {
            lastError = "stuck-in-" + st;
            restart();
        }
    }

    void stop() {
        running = false;
        if (thread != null) thread.interrupt();
    }

    String status() {
        return (connected ? (playing ? "playing" : "idle") : "not-connected")
                + ",stage=" + stage + "(" + (System.currentTimeMillis() - stageSince) / 1000 + "s)"
                + ",attempts=" + attempts + ",gen=" + generation + ",error=" + lastError;
    }

    private void stage(String s) {
        stage = s;
        stageSince = System.currentTimeMillis();
    }

    private static final class Loop implements Runnable {
        private final AudioBridge b;
        private final Context c;
        private final int gen;

        Loop(AudioBridge b, Context c, int gen) {
            this.b = b;
            this.c = c;
            this.gen = gen;
        }

        private boolean current() {
            return b.running && b.generation == gen;
        }

        /** Report progress only while this is the current player (an abandoned one stays quiet). */
        private void st(String stage) {
            if (current()) b.stage(stage);
        }

        @Override
        public void run() {
            while (current()) {
                Socket s = new Socket();
                AudioTrack track = null;
                try {
                    b.attempts++;
                    st("connect");
                    s.connect(new InetSocketAddress("127.0.0.1", PORT), 1000);
                    s.setSoTimeout(500);
                    st("new-track");
                    track = newTrack(c);
                    if (!current()) return;
                    b.connected = true;
                    b.pumpBeat = System.currentTimeMillis();
                    st("pump");
                    pump(s.getInputStream(), track);
                } catch (IOException e) {
                    // receiver not running (desktop stopped) or the track died: try again later
                    b.lastError = e.getClass().getSimpleName();
                } catch (RuntimeException e) {
                    // Android audio errors (e.g. while the monitor is unplugged/re-plugged) must not
                    // kill this thread — an uncaught exception crashes the app and Android then
                    // switches its accessibility service off.
                    b.lastError = e.getClass().getSimpleName();
                    Log.w(Screens.TAG, "phone speaker: " + e);
                } finally {
                    if (current()) {
                        b.connected = false;
                        b.playing = false;
                    }
                    st("close-socket");
                    try {
                        s.close();
                    } catch (IOException ignored) {
                    }
                    st("release-track");
                    if (track != null) track.release();
                }
                if (!current()) return;
                st("wait");
                sleep(3000);
            }
        }

        private void pump(InputStream in, AudioTrack track) throws IOException {
            byte[] buf = new byte[RATE / 50 * 4];   // 20 ms of s16le stereo
            long lastSound = 0;
            while (current()) {
                b.pumpBeat = System.currentTimeMillis();
                int n;
                try {
                    n = in.read(buf);
                } catch (SocketTimeoutException e) {
                    pause(track);
                    continue;
                }
                if (n < 0) return;
                long now = System.currentTimeMillis();
                if (!silent(buf, n)) lastSound = now;
                if (now - lastSound > PAUSE_AFTER_SILENCE_MS) {
                    pause(track);
                    continue;
                }
                if (!b.playing) {
                    if (track.getState() != AudioTrack.STATE_INITIALIZED) {
                        throw new IOException("AudioTrack not initialised");
                    }
                    track.play();
                    b.playing = true;
                }
                if (track.write(buf, 0, n & ~3) < 0) {
                    // e.g. ERROR_DEAD_OBJECT after Android re-routed audio: rebuild the track
                    throw new IOException("AudioTrack write failed");
                }
            }
        }

        private void pause(AudioTrack track) {
            if (b.playing) {
                track.pause();
                track.flush();
                b.playing = false;
            }
        }

        private static boolean silent(byte[] buf, int n) {
            for (int i = 0; i < n; i++) {
                if (buf[i] != 0) return false;
            }
            return true;
        }

        private static AudioTrack newTrack(Context c) {
            int min = AudioTrack.getMinBufferSize(RATE, AudioFormat.CHANNEL_OUT_STEREO,
                    AudioFormat.ENCODING_PCM_16BIT);
            AudioTrack t = new AudioTrack.Builder()
                    // USAGE_ALARM, not MEDIA. While a monitor is connected, Android routes media to
                    // it and mutes the media volume group on the phone speaker (so sound doesn't
                    // play twice) — even if the monitor has no speakers. Measured: a MEDIA track
                    // on the speaker output gets gain -inf; an ALARM track is audible. Apps cannot
                    // change media routing (system permission), and `cmd audio` has no routing
                    // command. Loudness follows Android's alarm volume.
                    .setAudioAttributes(new AudioAttributes.Builder()
                            .setUsage(AudioAttributes.USAGE_ALARM)
                            .setContentType(AudioAttributes.CONTENT_TYPE_MUSIC)
                            .build())
                    .setAudioFormat(new AudioFormat.Builder()
                            .setEncoding(AudioFormat.ENCODING_PCM_16BIT)
                            .setSampleRate(RATE)
                            .setChannelMask(AudioFormat.CHANNEL_OUT_STEREO)
                            .build())
                    .setBufferSizeInBytes(Math.max(min * 2, RATE / 10 * 4))   // >= 100 ms
                    .setTransferMode(AudioTrack.MODE_STREAM)
                    .build();
            AudioManager am = (AudioManager) c.getSystemService(Context.AUDIO_SERVICE);
            for (AudioDeviceInfo d : am.getDevices(AudioManager.GET_DEVICES_OUTPUTS)) {
                if (d.getType() == AudioDeviceInfo.TYPE_BUILTIN_SPEAKER) {
                    t.setPreferredDevice(d);
                    break;
                }
            }
            return t;
        }

        private static void sleep(long ms) {
            try {
                Thread.sleep(ms);
            } catch (InterruptedException ignored) {
            }
        }
    }
}
