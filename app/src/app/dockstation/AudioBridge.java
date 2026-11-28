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

    private final Thread thread;
    private volatile boolean running = true;
    volatile boolean connected;
    volatile boolean playing;

    AudioBridge(Context context) {
        thread = new Thread(new Loop(this, context.getApplicationContext()), "dockstation-audio");
        thread.setDaemon(true);
        thread.start();
    }

    void stop() {
        running = false;
        thread.interrupt();
    }

    String status() {
        return connected ? (playing ? "playing" : "idle") : "not-connected";
    }

    private static final class Loop implements Runnable {
        private final AudioBridge b;
        private final Context c;

        Loop(AudioBridge b, Context c) {
            this.b = b;
            this.c = c;
        }

        @Override
        public void run() {
            while (b.running) {
                Socket s = new Socket();
                AudioTrack track = null;
                try {
                    s.connect(new InetSocketAddress("127.0.0.1", PORT), 1000);
                    s.setSoTimeout(500);
                    b.connected = true;
                    track = newTrack(c);
                    pump(s.getInputStream(), track);
                } catch (IOException e) {
                    // receiver not running (desktop stopped) or the track died: try again later
                } catch (RuntimeException e) {
                    // Android audio errors (e.g. while the monitor is unplugged/re-plugged) must not
                    // kill this thread — an uncaught exception crashes the app and Android then
                    // switches its accessibility service off.
                    Log.w(Screens.TAG, "phone speaker: " + e);
                } finally {
                    b.connected = false;
                    b.playing = false;
                    if (track != null) track.release();
                    try {
                        s.close();
                    } catch (IOException ignored) {
                    }
                }
                sleep(3000);
            }
        }

        private void pump(InputStream in, AudioTrack track) throws IOException {
            byte[] buf = new byte[RATE / 50 * 4];   // 20 ms of s16le stereo
            long lastSound = 0;
            while (b.running) {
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
