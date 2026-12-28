#!/usr/bin/env python3
# Test tool of lsn-prepush-guard-test.sh and lsn-prepush-scripts-test.sh (ADR-0030): forge a commit-graph file in a THROWAWAY repository.
# It rewrites the first parent of one commit in the commit-data chunk, so that git (with core.commitGraph on) believes that <new parent> is the
# parent of <child>, whatever the real history says. The guard and lsn-push.sh must not trust that file: they run with core.commitGraph=false.
# Usage: python3 -I lsn-prepush-forge-graph.py <commit-graph file> <child sha> <new first parent sha>
# Both commits must be in the file (git commit-graph write --reachable --no-changed-paths). Never run it on a real repository.
import struct
import sys

if len(sys.argv) != 4:
    sys.exit("usage: lsn-prepush-forge-graph.py <commit-graph file> <child sha> <new first parent sha>")
path, child, parent = sys.argv[1], bytes.fromhex(sys.argv[2]), bytes.fromhex(sys.argv[3])
with open(path, "rb") as f:
    b = bytearray(f.read())
if b[0:4] != b"CGPH":
    sys.exit("not a commit-graph file")
hl = 20 if b[5] == 1 else 32                       # the hash version: 1 = SHA-1, 2 = SHA-256
chunks = {}
for i in range(b[6] + 1):
    off = 8 + 12 * i
    chunks[bytes(b[off:off + 4])] = struct.unpack(">Q", b[off + 4:off + 12])[0]
oidl, cdat = chunks[b"OIDL"], chunks[b"CDAT"]      # the sorted list of oids, and one record per commit: tree oid, parent1, parent2, generation, date
n = (cdat - oidl) // hl
oids = [bytes(b[oidl + i * hl:oidl + (i + 1) * hl]) for i in range(n)]
ci, pi = oids.index(child), oids.index(parent)
rec = cdat + ci * (hl + 16)
b[rec + hl:rec + hl + 4] = struct.pack(">I", pi)   # parent1 = the index of the new parent in the oid list
with open(path, "wb") as f:
    f.write(b)
