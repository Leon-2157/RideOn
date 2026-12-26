package com.rideon.page_toko

import java.io.BufferedInputStream
import java.io.BufferedOutputStream
import java.io.DataInputStream
import java.io.File
import java.io.FileInputStream
import java.io.FileOutputStream
import java.io.RandomAccessFile
import java.security.MessageDigest
import java.util.zip.GZIPInputStream

/**
 * Applies a GZIP-compressed RDPATCH1 binary delta patch against the currently
 * installed base APK (ApplicationInfo.sourceDir) to reconstruct a byte-for-byte
 * identical signed release APK, verified by SHA-256.
 */
object ApkDeltaPatcher {
    private val MAGIC = "RDPATCH1".toByteArray(Charsets.US_ASCII)
    private const val OP_END: Byte = 0
    private const val OP_COPY: Byte = 1
    private const val OP_DATA: Byte = 2
    private const val CHUNK_BUF = 64 * 1024

    fun apply(
        oldApkPath: String,
        patchPath: String,
        outputApkPath: String,
        expectedSha256Hex: String? = null,
    ): Boolean {
        val oldApkFile = File(oldApkPath)
        val patchFile = File(patchPath)
        val outFile = File(outputApkPath)
        if (!oldApkFile.exists() || !patchFile.exists()) {
            throw IllegalArgumentException("File APK lama atau patch tidak ditemukan.")
        }
        outFile.parentFile?.mkdirs()
        if (outFile.exists()) outFile.delete()

        val digest = MessageDigest.getInstance("SHA-256")
        val buf = ByteArray(CHUNK_BUF)
        var writtenBytes = 0L

        RandomAccessFile(oldApkFile, "r").use { oldRaf ->
            DataInputStream(
                GZIPInputStream(BufferedInputStream(FileInputStream(patchFile), CHUNK_BUF))
            ).use { din ->
                val magic = ByteArray(8)
                din.readFully(magic)
                if (!magic.contentEquals(MAGIC)) {
                    throw IllegalStateException("Format file patch tidak valid.")
                }

                val patchExpectedHash = ByteArray(32)
                din.readFully(patchExpectedHash)
                val expectedSize = din.readLong()
                if (expectedSize <= 0L) {
                    throw IllegalStateException("Ukuran target patch tidak valid.")
                }

                BufferedOutputStream(FileOutputStream(outFile), CHUNK_BUF).use { out ->
                    loop@ while (true) {
                        val op = din.readByte()
                        when (op) {
                            OP_END -> break@loop
                            OP_COPY -> {
                                val offset = din.readLong()
                                var remaining = din.readInt()
                                if (offset < 0L || remaining < 0 || offset + remaining > oldRaf.length()) {
                                    throw IllegalStateException("Offset COPY patch di luar batas APK lama.")
                                }
                                oldRaf.seek(offset)
                                while (remaining > 0) {
                                    val toRead = minOf(remaining, buf.size)
                                    oldRaf.readFully(buf, 0, toRead)
                                    out.write(buf, 0, toRead)
                                    digest.update(buf, 0, toRead)
                                    writtenBytes += toRead
                                    remaining -= toRead
                                }
                            }
                            OP_DATA -> {
                                var remaining = din.readInt()
                                if (remaining < 0) {
                                    throw IllegalStateException("Panjang DATA patch tidak valid.")
                                }
                                while (remaining > 0) {
                                    val toRead = minOf(remaining, buf.size)
                                    din.readFully(buf, 0, toRead)
                                    out.write(buf, 0, toRead)
                                    digest.update(buf, 0, toRead)
                                    writtenBytes += toRead
                                    remaining -= toRead
                                }
                            }
                            else -> throw IllegalStateException("Opcode patch tidak dikenal: $op")
                        }
                    }
                    out.flush()
                }

                if (writtenBytes != expectedSize) {
                    outFile.delete()
                    throw IllegalStateException(
                        "Ukuran hasil patch tidak cocok ($writtenBytes != $expectedSize)."
                    )
                }

                val actualHash = digest.digest()
                if (!actualHash.contentEquals(patchExpectedHash)) {
                    outFile.delete()
                    throw IllegalStateException("Verifikasi SHA-256 patch gagal.")
                }
                if (!expectedSha256Hex.isNullOrBlank()) {
                    val actualHex = actualHash.joinToString("") { "%02x".format(it) }
                    if (!actualHex.equals(expectedSha256Hex.trim(), ignoreCase = true)) {
                        outFile.delete()
                        throw IllegalStateException("Verifikasi SHA-256 server gagal.")
                    }
                }
            }
        }
        return true
    }
}
