import java.io.ByteArrayOutputStream;
import java.io.File;
import java.io.FileInputStream;
import java.io.FileOutputStream;
import java.io.IOException;
import java.io.InputStream;
import java.nio.charset.StandardCharsets;
import java.time.LocalDateTime;
import java.util.Enumeration;
import java.util.zip.CRC32;
import java.util.zip.ZipEntry;
import java.util.zip.ZipFile;
import java.util.zip.ZipOutputStream;

/**
 * Repacks aapt2 output APK with classes.dex and assets, ensuring all STORED
 * entries (notably resources.arsc) begin at a 4-byte aligned file offset.
 */
public final class ApkPacker {
    private static final class CountingOutputStream extends java.io.FilterOutputStream {
        long bytesWritten;

        CountingOutputStream(java.io.OutputStream out) {
            super(out);
        }

        @Override
        public void write(int b) throws IOException {
            out.write(b);
            bytesWritten++;
        }

        @Override
        public void write(byte[] b, int off, int len) throws IOException {
            out.write(b, off, len);
            bytesWritten += len;
        }
    }

    public static void main(String[] args) throws Exception {
        if (args.length < 4 || (args.length % 2) != 0) {
            System.err.println("Usage: ApkPacker <base.apk> <out.apk> [<zipPath> <filePath> ...]");
            System.exit(2);
        }

        File baseApk = new File(args[0]);
        File outApk = new File(args[1]);

        try (ZipFile zf = new ZipFile(baseApk);
             CountingOutputStream cos = new CountingOutputStream(new FileOutputStream(outApk));
             ZipOutputStream zos = new ZipOutputStream(cos)) {

            Enumeration<? extends ZipEntry> entries = zf.entries();
            while (entries.hasMoreElements()) {
                ZipEntry inEntry = entries.nextElement();
                if (inEntry.isDirectory()) {
                    continue;
                }
                byte[] data = readAll(zf.getInputStream(inEntry));
                boolean store = inEntry.getMethod() == ZipEntry.STORED
                        || inEntry.getName().endsWith(".arsc");
                writeEntry(zos, cos, inEntry.getName(), data, store);
            }

            for (int i = 2; i < args.length; i += 2) {
                String entryName = args[i];
                File src = new File(args[i + 1]);
                byte[] data = readAll(new FileInputStream(src));
                boolean store = entryName.equals("classes.dex");
                writeEntry(zos, cos, entryName, data, store);
            }
        }

        verifyAligned(outApk);
    }

    private static void writeEntry(ZipOutputStream zos, CountingOutputStream cos,
                                   String name, byte[] data, boolean store) throws IOException {
        ZipEntry outEntry = new ZipEntry(name);
        outEntry.setTimeLocal(LocalDateTime.of(2020, 1, 1, 0, 0));
        if (store) {
            outEntry.setMethod(ZipEntry.STORED);
            outEntry.setSize(data.length);
            outEntry.setCompressedSize(data.length);
            CRC32 crc = new CRC32();
            crc.update(data);
            outEntry.setCrc(crc.getValue());

            zos.flush();
            byte[] nameBytes = name.getBytes(StandardCharsets.UTF_8);
            long dataStartNoExtra = cos.bytesWritten + 30L + nameBytes.length;
            int pad = (int) ((4L - (dataStartNoExtra % 4L)) % 4L);
            if (pad > 0) {
                outEntry.setExtra(new byte[pad]);
            }
        } else {
            outEntry.setMethod(ZipEntry.DEFLATED);
        }

        zos.putNextEntry(outEntry);
        zos.write(data);
        zos.closeEntry();
        zos.flush();
    }

    private static byte[] readAll(InputStream in) throws IOException {
        try (InputStream closeable = in; ByteArrayOutputStream bos = new ByteArrayOutputStream()) {
            byte[] buf = new byte[8192];
            int n;
            while ((n = closeable.read(buf)) != -1) {
                bos.write(buf, 0, n);
            }
            return bos.toByteArray();
        }
    }

    private static void verifyAligned(File apk) throws IOException {
        byte[] all = readAll(new FileInputStream(apk));
        int eocd = -1;
        for (int i = all.length - 22; i >= Math.max(0, all.length - 65558); i--) {
            if (all[i] == 0x50 && all[i + 1] == 0x4b && all[i + 2] == 0x05 && all[i + 3] == 0x06) {
                eocd = i;
                break;
            }
        }
        if (eocd < 0) {
            throw new IOException("EOCD not found in " + apk);
        }
        int cdSize = u32(all, eocd + 12);
        int cdOff = u32(all, eocd + 16);
        int p = cdOff;
        boolean foundArsc = false;
        boolean foundDex = false;
        while (p < cdOff + cdSize) {
            int method = u16(all, p + 10);
            int nl = u16(all, p + 28);
            int el = u16(all, p + 30);
            int cl = u16(all, p + 32);
            int lfh = u32(all, p + 42);
            String name = new String(all, p + 46, nl, StandardCharsets.UTF_8);
            int lfhNl = u16(all, lfh + 26);
            int lfhEl = u16(all, lfh + 28);
            long dataOff = lfh + 30L + lfhNl + lfhEl;
            if (method == 0 && (dataOff % 4L) != 0) {
                throw new IOException("Misaligned STORED entry: " + name + " at offset " + dataOff);
            }
            if ("resources.arsc".equals(name)) {
                if (method != 0) {
                    throw new IOException("resources.arsc must be STORED (uncompressed)");
                }
                foundArsc = true;
            }
            if ("classes.dex".equals(name)) {
                foundDex = true;
            }
            p += 46 + nl + el + cl;
        }
        if (!foundArsc || !foundDex) {
            throw new IOException("Missing required APK entry (arsc=" + foundArsc + ", dex=" + foundDex + ")");
        }
    }

    private static int u16(byte[] b, int o) {
        return (b[o] & 0xff) | ((b[o + 1] & 0xff) << 8);
    }

    private static int u32(byte[] b, int o) {
        return (b[o] & 0xff)
                | ((b[o + 1] & 0xff) << 8)
                | ((b[o + 2] & 0xff) << 16)
                | ((b[o + 3] & 0xff) << 24);
    }
}
