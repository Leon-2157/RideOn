#!/usr/bin/env node
/**
 * Generate or verify a GZIP-compressed RDPATCH1 binary delta patch between two APKs.
 * Zero external dependencies (Node.js built-ins only).
 *
 * Usage:
 *   node scripts/generate_apk_patch.mjs <old.apk> <new.apk> <output.patch>
 *   node scripts/generate_apk_patch.mjs --verify <old.apk> <patch.patch> <expected.apk>
 */

import crypto from 'node:crypto';
import fs from 'node:fs';
import zlib from 'node:zlib';

const MAGIC = Buffer.from('RDPATCH1', 'ascii');
const OP_END = 0;
const OP_COPY = 1;
const OP_DATA = 2;
const BLOCK_SIZE = 1024;
const MAX_DATA_CHUNK = 16 * 1024 * 1024;

function hashBlock(buf, offset) {
  // Fast FNV-1a-style 32-bit hash sampled across the full block
  let h = 2166136261 >>> 0;
  const end = offset + BLOCK_SIZE;
  for (let i = offset; i < end; i += 4) {
    h ^= buf[i] | (buf[i + 1] << 8) | (buf[i + 2] << 16) | (buf[i + 3] << 24);
    h = Math.imul(h, 16777619) >>> 0;
  }
  return h;
}

function blocksEqual(a, aOff, b, bOff, len) {
  for (let i = 0; i < len; i++) {
    if (a[aOff + i] !== b[bOff + i]) return false;
  }
  return true;
}

function sha256(buf) {
  return crypto.createHash('sha256').update(buf).digest();
}

function generatePatch(oldPath, newPath, outPath) {
  const oldBuf = fs.readFileSync(oldPath);
  const newBuf = fs.readFileSync(newPath);
  const newHash = sha256(newBuf);

  // Build hash index of non-overlapping blocks in old APK
  const index = new Map();
  for (let off = 0; off + BLOCK_SIZE <= oldBuf.length; off += BLOCK_SIZE) {
    const h = hashBlock(oldBuf, off);
    if (!index.has(h)) {
      index.set(h, off);
    }
  }

  const chunks = [];
  const header = Buffer.alloc(48);
  MAGIC.copy(header, 0);
  newHash.copy(header, 8);
  header.writeBigInt64BE(BigInt(newBuf.length), 40);
  chunks.push(header);

  let dataStart = -1;
  let totalCopy = 0;
  let totalData = 0;

  function flushData(endPos) {
    if (dataStart < 0 || endPos <= dataStart) {
      dataStart = -1;
      return;
    }
    let off = dataStart;
    while (off < endPos) {
      const len = Math.min(endPos - off, MAX_DATA_CHUNK);
      const cmd = Buffer.alloc(5);
      cmd.writeUInt8(OP_DATA, 0);
      cmd.writeInt32BE(len, 1);
      chunks.push(cmd, newBuf.subarray(off, off + len));
      totalData += len;
      off += len;
    }
    dataStart = -1;
  }

  function emitCopy(oldOff, len) {
    const cmd = Buffer.alloc(13);
    cmd.writeUInt8(OP_COPY, 0);
    cmd.writeBigInt64BE(BigInt(oldOff), 1);
    cmd.writeInt32BE(len, 9);
    chunks.push(cmd);
    totalCopy += len;
  }

  let pos = 0;
  while (pos < newBuf.length) {
    let matchedOldOff = -1;
    if (pos + BLOCK_SIZE <= newBuf.length) {
      const h = hashBlock(newBuf, pos);
      const cand = index.get(h);
      if (cand !== undefined && blocksEqual(oldBuf, cand, newBuf, pos, BLOCK_SIZE)) {
        matchedOldOff = cand;
      }
    }

    if (matchedOldOff >= 0) {
      flushData(pos);
      let matchLen = BLOCK_SIZE;
      const maxLen = Math.min(oldBuf.length - matchedOldOff, newBuf.length - pos);
      while (matchLen < maxLen && oldBuf[matchedOldOff + matchLen] === newBuf[pos + matchLen]) {
        matchLen++;
      }
      emitCopy(matchedOldOff, matchLen);
      pos += matchLen;
    } else {
      if (dataStart < 0) dataStart = pos;
      // Fast-skip by 1 byte so shifted matches (e.g. after libapp.so) re-sync cleanly
      pos += 1;
    }
  }
  flushData(newBuf.length);
  chunks.push(Buffer.from([OP_END]));

  const rawPatch = Buffer.concat(chunks);
  const gzPatch = zlib.gzipSync(rawPatch, { level: 6 });
  fs.writeFileSync(outPath, gzPatch);

  const ratio = ((gzPatch.length / newBuf.length) * 100).toFixed(1);
  console.log(JSON.stringify({
    status: 'ok',
    old_size: oldBuf.length,
    new_size: newBuf.length,
    patch_size: gzPatch.length,
    patch_ratio_pct: Number(ratio),
    copied_bytes: totalCopy,
    literal_bytes: totalData,
    target_sha256: newHash.toString('hex'),
    output: outPath,
  }, null, 2));
}

function verifyPatch(oldPath, patchPath, expectedPath) {
  const oldBuf = fs.readFileSync(oldPath);
  const rawPatch = zlib.gunzipSync(fs.readFileSync(patchPath));
  const expectedBuf = fs.readFileSync(expectedPath);

  if (!rawPatch.subarray(0, 8).equals(MAGIC)) {
    throw new Error('Invalid RDPATCH1 magic header');
  }
  const expectedHash = rawPatch.subarray(8, 40);
  const expectedSize = Number(rawPatch.readBigInt64BE(40));

  const outParts = [];
  let cursor = 48;
  let written = 0;

  while (cursor < rawPatch.length) {
    const op = rawPatch.readUInt8(cursor);
    cursor += 1;
    if (op === OP_END) break;
    if (op === OP_COPY) {
      const off = Number(rawPatch.readBigInt64BE(cursor));
      const len = rawPatch.readInt32BE(cursor + 8);
      cursor += 12;
      outParts.push(oldBuf.subarray(off, off + len));
      written += len;
    } else if (op === OP_DATA) {
      const len = rawPatch.readInt32BE(cursor);
      cursor += 4;
      outParts.push(rawPatch.subarray(cursor, cursor + len));
      cursor += len;
      written += len;
    } else {
      throw new Error(`Unknown opcode: ${op}`);
    }
  }

  const rebuilt = Buffer.concat(outParts);
  const actualHash = sha256(rebuilt);

  if (written !== expectedSize || rebuilt.length !== expectedBuf.length) {
    throw new Error(`Size mismatch: rebuilt=${rebuilt.length} expected=${expectedBuf.length}`);
  }
  if (!actualHash.equals(expectedHash) || !actualHash.equals(sha256(expectedBuf))) {
    throw new Error('SHA-256 mismatch after patch reconstruction');
  }
  console.log(JSON.stringify({
    status: 'verified',
    rebuilt_size: rebuilt.length,
    sha256: actualHash.toString('hex'),
  }, null, 2));
}

const args = process.argv.slice(2);
if (args[0] === '--verify' && args.length === 4) {
  verifyPatch(args[1], args[2], args[3]);
} else if (args.length === 3) {
  generatePatch(args[0], args[1], args[2]);
} else {
  console.error('Usage: node scripts/generate_apk_patch.mjs <old.apk> <new.apk> <output.patch>');
  console.error('       node scripts/generate_apk_patch.mjs --verify <old.apk> <patch> <expected.apk>');
  process.exit(1);
}
