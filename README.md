# cm-server-bootstrap

Two small scripts to prepare a Linux server for Candidate Management. Public on purpose: a new server
can download them with `curl`, no login needed. No application code, no secret, no data here.

| File | What it does | Changes the server? |
|---|---|---|
| `server-facts.sh` | Prints what the server is (processor, memory, disk, tools, network reach) | No (read-only, no sudo) |
| `bootstrap.sh` | Makes a read-only deploy key, waits while it is added to the private application repo, checks GitHub's host key, clones the application at a version tag, installs the `cm-server` command | Yes (sudo) |

```
curl -fsSLO https://raw.githubusercontent.com/johlem/cm-server-bootstrap/main/server-facts.sh
bash server-facts.sh > server-facts.txt
```

`SHA256SUMS` lists each file's fingerprint: `sha256sum -c SHA256SUMS` after download.
The source of truth is the private application repo (`ops/server/`); this repo is a copy.
