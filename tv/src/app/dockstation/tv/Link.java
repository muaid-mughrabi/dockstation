package app.dockstation.tv;

import android.media.AudioAttributes;
import android.media.AudioFormat;
import android.media.AudioTrack;
import android.media.MediaCodec;
import android.media.MediaCodecInfo;
import android.media.MediaFormat;
import android.util.Log;
import android.view.Surface;

import java.io.BufferedInputStream;
import java.io.DataInputStream;
import java.io.IOException;
import java.io.OutputStream;
import java.net.DatagramPacket;
import java.net.DatagramSocket;
import java.net.InetAddress;
import java.net.InetSocketAddress;
import java.net.Socket;
import java.net.SocketTimeoutException;
import java.nio.ByteBuffer;
import java.nio.charset.StandardCharsets;
import java.util.ArrayList;
import java.util.List;
import java.util.concurrent.LinkedBlockingQueue;

/**
 * Connection to the phone's stream relay (termux/stream.py; the protocol is described there).
 * Reconnects by itself; finds the phone with a broadcast if its address is unknown or changed.
 */
final class Link extends Thread {
    static final String TAG = "DockstationScreen";
    private static final int PORT = 47820;
    private static final int CODEC_H264 = 0x68323634, CODEC_H265 = 0x68323635, CODEC_AV1 = 0x00617631;
    private static final int CODEC_RAW = 0x00726177;   // 16-bit little-endian stereo PCM, 48 kHz

    final Surface surface;
    private final ScreenActivity activity;
    private final String key;
    private final int wantWidth, wantHeight;
    private String host;
    private volatile boolean stopped;
    private volatile boolean streaming;
    private volatile Socket socket;
    private final LinkedBlockingQueue<String> outbox = new LinkedBlockingQueue<>();
    private Video video;
    private AudioTrack audio;
    private String videoMime;
    private volatile int width, height;
    private final boolean localPointer;
    private long statsSince, pingSent;
    private int rttMs = -1;

    Link(ScreenActivity activity, Surface surface, String key, String host, int width, int height,
         boolean localPointer) {
        super("dockstation-link");
        this.activity = activity;
        this.surface = surface;
        this.key = key;
        this.host = host;
        this.wantWidth = width;
        this.wantHeight = height;
        this.width = width;
        this.height = height;
        this.localPointer = localPointer;
    }

    boolean streaming() {
        return streaming;
    }

    int width() {
        return width;
    }

    int height() {
        return height;
    }

    /** Queue an input event line (any thread). */
    void send(String line) {
        if (streaming) outbox.offer(line);
    }

    /** Stop and wait briefly, so the decoder lets go of the screen before it disappears. */
    void shutdown() {
        stopped = true;
        interrupt();
        closeSocket();
        try {
            join(1500);
        } catch (InterruptedException ignored) {
        }
    }

    @Override
    public void run() {
        while (!stopped) {
            String problem;
            try {
                session();
                problem = "The phone ended the stream.";
            } catch (IOException | RuntimeException e) {
                Log.w(TAG, "stream: " + e);
                problem = e.getMessage() != null ? e.getMessage() : e.toString();
            } finally {
                streaming = false;
                closeSocket();
                release();
            }
            if (stopped) break;
            activity.showStatus(problem + "\nTrying again...");
            try {
                Thread.sleep(3000);
            } catch (InterruptedException e) {
                break;
            }
        }
    }

    private void session() throws IOException {
        if (key.isEmpty()) {
            throw new IOException("Not set up yet: run android/install-tv.sh on the computer.");
        }
        Socket s = connect();
        socket = s;
        OutputStream out = s.getOutputStream();
        out.write(("hello " + key + " " + wantWidth + " " + wantHeight + " 160\n").getBytes(StandardCharsets.UTF_8));
        DataInputStream in = new DataInputStream(new BufferedInputStream(s.getInputStream(), 1 << 16));
        String answer = readLine(in);
        if (!"ok".equals(answer)) {
            throw new IOException("The phone refused this TV (wrong key). Run android/install-tv.sh again.");
        }
        s.setSoTimeout(0);
        Writer writer = new Writer(out, outbox);
        writer.start();
        try {
            loop(in);
        } finally {
            writer.interrupt();
        }
    }

    private Socket connect() throws IOException {
        IOException last = null;
        for (int attempt = 0; attempt < 2; attempt++) {
            if (host.isEmpty() || attempt > 0) {
                activity.showStatus("Looking for the phone...");
                String found = discover();
                if (found == null) break;
                host = found;
                activity.rememberHost(found);
            }
            activity.showStatus("Connecting to the phone (" + host + ")...");
            Socket s = new Socket();
            try {
                s.setTcpNoDelay(true);
                s.setReceiveBufferSize(1 << 20);
                s.connect(new InetSocketAddress(host, PORT), 3000);
                s.setSoTimeout(30000);   // the first answer; the stream itself has no timeout
                return s;
            } catch (IOException e) {
                s.close();
                last = e;
            }
        }
        throw new IOException("Phone not found on this network. Is Linux running on the phone (Termux open)?"
                + (last != null ? " (" + last.getMessage() + ")" : ""));
    }

    /** Broadcast "dockstation?"; the phone's relay answers. */
    private static String discover() {
        DatagramSocket d = null;
        try {
            d = new DatagramSocket();
            d.setBroadcast(true);
            d.setSoTimeout(700);
            byte[] q = "dockstation?".getBytes(StandardCharsets.UTF_8);
            byte[] buf = new byte[256];
            for (int i = 0; i < 3; i++) {
                d.send(new DatagramPacket(q, q.length, InetAddress.getByName("255.255.255.255"), PORT));
                try {
                    DatagramPacket p = new DatagramPacket(buf, buf.length);
                    d.receive(p);
                    if (new String(p.getData(), 0, p.getLength(), StandardCharsets.UTF_8).startsWith("dockstation ")) {
                        return p.getAddress().getHostAddress();
                    }
                } catch (SocketTimeoutException ignored) {
                }
            }
        } catch (IOException e) {
            Log.w(TAG, "discovery: " + e);
        } finally {
            if (d != null) d.close();
        }
        return null;
    }

    private void loop(DataInputStream in) throws IOException {
        while (!stopped) {
            int type = in.readUnsignedByte();
            int len = in.readInt();
            if (len < 0 || len > 32 << 20) throw new IOException("Bad message from the phone");
            switch (type) {
                case 'I': {
                    byte[] text = new byte[len];
                    in.readFully(text);
                    activity.showStatus(new String(text, StandardCharsets.UTF_8));
                    break;
                }
                case 'C': {
                    int stream = in.readUnsignedByte();
                    int codec = in.readInt();
                    if (stream == 'v') videoMime = mime(codec);
                    else if (stream == 'a' && codec == CODEC_RAW) startAudio();
                    break;
                }
                case 'S': {
                    width = in.readInt();
                    height = in.readInt();
                    if (video != null) video.release();
                    video = new Video(videoMime, width, height, surface, this);
                    if (!streaming) {
                        streaming = true;
                        if (localPointer) send("c 0");   // the TV draws the pointer: hide Linux's
                        send("s decoder " + video.describe());
                        statsSince = System.nanoTime();
                    }
                    break;
                }
                case 'V':
                case 'A': {
                    int flags = in.readUnsignedByte();
                    long pts = in.readLong();
                    byte[] data = new byte[len - 9];
                    in.readFully(data);
                    if (type == 'V' && video != null) video.queue(data, pts, (flags & 1) != 0);
                    else if (type == 'A' && audio != null) audio.write(data, 0, data.length, AudioTrack.WRITE_NON_BLOCKING);
                    break;
                }
                case 'P': {
                    in.skipBytes(len);
                    if (pingSent != 0) rttMs = (int) ((System.nanoTime() - pingSent) / 1_000_000);
                    pingSent = 0;
                    break;
                }
                default:
                    in.skipBytes(len);
            }
            stats();
        }
    }

    /** Every 10 s: frames shown per second and the network round trip, to the phone's log. */
    private void stats() {
        long now = System.nanoTime();
        if (!streaming || video == null || now - statsSince < 10_000_000_000L) return;
        double secs = (now - statsSince) / 1e9;
        send(String.format(java.util.Locale.ROOT, "s shown %.0f fps, network round trip %d ms",
                video.takeFrames() / secs, rttMs));
        statsSince = now;
        pingSent = now;
        send("p 1");
    }

    void firstFrame() {
        activity.showStatus(null);
    }

    private static String mime(int codec) {
        switch (codec) {
            case CODEC_H265: return MediaFormat.MIMETYPE_VIDEO_HEVC;
            case CODEC_AV1: return MediaFormat.MIMETYPE_VIDEO_AV1;
            case CODEC_H264:
            default: return MediaFormat.MIMETYPE_VIDEO_AVC;
        }
    }

    private void startAudio() {
        int rate = 48000;
        int ch = AudioFormat.CHANNEL_OUT_STEREO, enc = AudioFormat.ENCODING_PCM_16BIT;
        int min = AudioTrack.getMinBufferSize(rate, ch, enc);
        audio = new AudioTrack.Builder()
                .setAudioAttributes(new AudioAttributes.Builder()
                        .setUsage(AudioAttributes.USAGE_MEDIA)
                        .setContentType(AudioAttributes.CONTENT_TYPE_MUSIC).build())
                .setAudioFormat(new AudioFormat.Builder().setSampleRate(rate).setChannelMask(ch)
                        .setEncoding(enc).build())
                // ~80 ms: absorbs Wi-Fi jitter; when full, new sound is dropped (no growing delay)
                .setBufferSizeInBytes(Math.max(min * 2, rate * 4 * 80 / 1000))
                .setPerformanceMode(AudioTrack.PERFORMANCE_MODE_LOW_LATENCY)
                .setTransferMode(AudioTrack.MODE_STREAM)
                .build();
        audio.play();
    }

    private void release() {
        if (video != null) video.release();
        video = null;
        if (audio != null) {
            try {
                audio.stop();
            } catch (IllegalStateException ignored) {
            }
            audio.release();
        }
        audio = null;
        outbox.clear();
    }

    private void closeSocket() {
        Socket s = socket;
        socket = null;
        if (s != null) {
            try {
                s.close();
            } catch (IOException ignored) {
            }
        }
    }

    private static String readLine(DataInputStream in) throws IOException {
        StringBuilder b = new StringBuilder();
        for (int c; (c = in.read()) != '\n'; ) {
            if (c < 0 || b.length() > 200) throw new IOException("The phone closed the connection.");
            b.append((char) c);
        }
        return b.toString().trim();
    }

    /** Sends queued input lines to the phone, several per write. */
    private static final class Writer extends Thread {
        private final OutputStream out;
        private final LinkedBlockingQueue<String> queue;

        Writer(OutputStream out, LinkedBlockingQueue<String> queue) {
            super("dockstation-input");
            this.out = out;
            this.queue = queue;
        }

        @Override
        public void run() {
            List<String> batch = new ArrayList<>();
            try {
                while (!isInterrupted()) {
                    batch.add(queue.take());
                    queue.drainTo(batch);
                    StringBuilder b = new StringBuilder();
                    for (String line : batch) b.append(line).append('\n');
                    batch.clear();
                    out.write(b.toString().getBytes(StandardCharsets.UTF_8));
                }
            } catch (InterruptedException | IOException ignored) {
            }
        }
    }

    /** Hardware video decoder drawing straight onto the screen, each frame as soon as it is decoded. */
    private static final class Video extends Thread {
        private final MediaCodec codec;
        private final Link link;
        private final String mime;
        private volatile boolean done;
        private volatile int frames;

        Video(String mime, int width, int height, Surface surface, Link link) throws IOException {
            super("dockstation-video");
            this.link = link;
            this.mime = mime;
            MediaFormat f = MediaFormat.createVideoFormat(mime, width, height);
            f.setInteger(MediaFormat.KEY_LOW_LATENCY, 1);
            f.setInteger(MediaFormat.KEY_PRIORITY, 0);   // real time
            codec = MediaCodec.createDecoderByType(mime);
            codec.configure(f, surface, null, 0);
            codec.start();
            start();
        }

        void queue(byte[] data, long pts, boolean config) {
            try {
                int i = codec.dequeueInputBuffer(500_000);
                if (i < 0) return;   // decoder stuck: drop this packet
                ByteBuffer b = codec.getInputBuffer(i);
                b.clear();
                b.put(data);
                codec.queueInputBuffer(i, 0, data.length, pts, config ? MediaCodec.BUFFER_FLAG_CODEC_CONFIG : 0);
            } catch (IllegalStateException e) {
                Log.w(TAG, "decoder input: " + e);
            }
        }

        @Override
        public void run() {
            MediaCodec.BufferInfo info = new MediaCodec.BufferInfo();
            boolean first = true;
            try {
                while (!done) {
                    int i = codec.dequeueOutputBuffer(info, 100_000);
                    if (i >= 0) {
                        codec.releaseOutputBuffer(i, true);
                        frames++;
                        if (first) {
                            first = false;
                            link.firstFrame();
                        }
                    }
                }
            } catch (IllegalStateException e) {
                if (!done) Log.w(TAG, "decoder output: " + e);
            }
        }

        int takeFrames() {
            int n = frames;
            frames = 0;
            return n;
        }

        String describe() {
            try {
                MediaCodecInfo info = codec.getCodecInfo();
                boolean low = info.getCapabilitiesForType(mime)
                        .isFeatureSupported(MediaCodecInfo.CodecCapabilities.FEATURE_LowLatency);
                return info.getName() + (info.isHardwareAccelerated() ? " (hardware)" : " (software)")
                        + ", low-latency " + (low ? "supported" : "not supported");
            } catch (RuntimeException e) {
                return "? " + e;
            }
        }

        void release() {
            done = true;
            try {
                join(500);
            } catch (InterruptedException ignored) {
            }
            try {
                codec.stop();
            } catch (IllegalStateException ignored) {
            }
            codec.release();
        }
    }
}
