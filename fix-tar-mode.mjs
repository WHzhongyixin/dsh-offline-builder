#!/usr/bin/env node
//
// fix-tar-mode.mjs —— 修正 tar 里指定成员的权限位（主要用于 install.sh 的可执行位）
//
// 为什么需要它：Windows 没有 unix 文件权限，Git Bash 的 chmod 只会改只读位，
// bsdtar 打出来的包会把这文件记成 0644，离线 Linux 机上 sudo ./install.sh 会
// Permission denied。本工具直接改写 tar 头部第 100 字节起的 mode 字段并重算
// 校验和——不依赖任何外部命令，只读改写归档本身。
//
// 用法：
//   node fix-tar-mode.mjs <tar 文件> <成员名> <八进制权限，如 0755>
//   node fix-tar-mode.mjs pack.tar install.sh 0755
//
// 注意：请在 gzip 之前、对未压缩的 tar 执行；成员名按归档内相对路径精确匹配
// 第一个命中的成员。

import { readFileSync, writeFileSync } from 'node:fs';

const [, , tarPath, wantedName, modeStr] = process.argv;

if (!tarPath || !wantedName || !modeStr) {
  console.error('用法：node fix-tar-mode.mjs <tar 文件> <成员名> <八进制权限，如 0755>');
  process.exit(2);
}

const buf = readFileSync(tarPath);

// mode 字段：100..108，7 位八进制 + NUL
const mode = ('0000000' + parseInt(modeStr, 8).toString(8)).slice(-7) + '\0';

let found = 0;
for (let off = 0; off + 512 <= buf.length; ) {
  const name = buf.subarray(off, off + 100).toString('latin1').replace(/\0.*$/, '');
  const sizeField = buf.subarray(off + 124, off + 136).toString('latin1').replace(/\0.*$/, '').trim();
  const size = parseInt(sizeField, 8) || 0;

  if (name === wantedName) {
    // 改写 mode
    buf.write(mode, off + 100, 8, 'latin1');
    // 校验和：checksum 字段（148..156）按空格求和后再写回（6 位八进制 + NUL + 空格）
    buf.fill(0x20, off + 148, off + 156);
    let sum = 0;
    for (let i = 0; i < 512; i++) sum += buf[off + i];
    buf.write(sum.toString(8).padStart(6, '0') + '\0 ', off + 148, 8, 'latin1');
    found = 1;
    break;
  }

  off += 512 + Math.ceil(size / 512) * 512;
}

if (!found) {
  console.error(`fix-tar-mode：tar 中找不到成员 ${wantedName}`);
  process.exit(1);
}

writeFileSync(tarPath, buf);
console.log(`fix-tar-mode：已将 ${wantedName} 的权限位改为 ${modeStr}（校验和已重算）`);