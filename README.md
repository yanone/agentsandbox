# agentsandbox

`box` runs any command-line program on Linux so that it can only see the folders and reach the websites you choose. That also holds for every program it starts.

It’s meant for programs you don’t fully trust with your files, such as coding agents, `npm install` or a script from the internet. If one of them turns hostile, it can’t read your other files or send them to a website you haven’t allowed.

## Install

You need Fedora 45 (systemd 258 or newer) and `sudo`.

```sh
./install.sh
```

To update, run `git pull` and `./install.sh` again. Programs in your boxes keep running, but their open connections are cut. SSH connections to boxes end.

## Quick start

A **box** is a closed room for one project. Make one, then put things in it:

```sh
box create website                       # a new, empty box called “website”
box grant website ~/Code/website         # it may see this folder
box allow website registry.npmjs.org     # it may reach this website
```

Now put `box run website` in front of any command:

```sh
cd ~/Code/website
box run website npm install
box run website npm test
box run website python3 script.py
box shell website                        # or open a terminal in the box
```

You can grant folders and allow websites at any time, also while a program is running.

Only here for T3 Code and coding agents? Go to the [complete setup](#complete-setup-t3-code-all-agents-all-lists).

## Getting a program to work in a box

`box` knows nothing about particular programs. Each one needs up to three things:

1. **It must be installed where the box can see it.** There are three places:

   | Installed | Who can use it | Example |
   |---|---|---|
   | For the whole system | You and every box | `sudo dnf install nodejs`, outside the box |
   | In the box’s own home folder | Only this box, not you | `npm install -g --prefix ~/.local cowsay`, in `box shell website` |
   | In a granted project folder | You and this box | `box run website npm install` puts packages in `node_modules` |

   Every box has a home folder of its own, separate from yours and from your projects. `box remove` deletes it. Programs in *your* home folder, such as `~/.local/bin`, are invisible to a box.

2. **It needs its folders:** `box grant`.
3. **It needs its websites:** `box allow`. If you don’t know which, run the program, then look at what was blocked:

   ```sh
   box log website                       # 2026-12-31 17:05:12  BLOCK api.example.com
   box allow website api.example.com
   ```

Programs also keep their logins and settings in the box’s home folder. So you log in once per box. Settings can be [shared](#sharing-settings-between-boxes).

In a loop such as `while read …; do box run …; done < list`, add `< /dev/null` to `box run`, as with `ssh`. Otherwise it reads the rest of the list.

**What doesn’t work in a box:** `sudo`, programs with windows, Docker and Podman, and internet connections other than HTTPS. Use Git over HTTPS, not SSH.

## Programs that keep running

```sh
box port website add 3000                # open port 3000 of the box on this computer
box start website npm run dev            # keep this running, also after a reboot
```

The dev server is now at `http://website.localhost:3000`. `box output website` shows what it prints, `box stop website` ends it, `box start website` starts it again, and `box restart website` does both, for example after an update. For something that only needs to run once in the background, use `box run website --background COMMAND`.

## Getting files out of a box

Files in a granted folder are already on your computer, in the same place. Files in the box’s home (`/home/agent`) can be copied out:

```sh
box run website cp /home/agent/report.pdf ~/Code/website/         # into a granted folder
box run website cat /home/agent/report.pdf > ~/Downloads/report.pdf    # to anywhere
sudo ls -la /var/lib/agentsandbox/website/home                    # the box’s home, seen from outside
```

Write `/home/agent`, not `~`, which your terminal would replace with your own home. Files in the box’s `/tmp` are gone when the command that wrote them ends.

## Connecting from your laptop

Say your boxes are on a desktop computer, and you want to work from a laptop. With SSH, the laptop can go straight into one box. It gets no account on the desktop and needs no `sudo` password.

1. **On the desktop**, make a key for the laptop. `my-laptop` is any name you like:

   ```sh
   box ssh myproject new-key my-laptop
   ```

2. Copy the block that the desktop shows. **On the laptop**, run it, which saves the key and the address of the desktop in `~/.ssh`:

   ```sh
   pbpaste | sh      # Mac
   cat | sh          # Linux: paste, then press Enter and Ctrl-D
   ```

   Don’t paste the block directly into the terminal: it contains the key, which would stay in the terminal’s history.

3. **On the laptop**, connect:

   ```sh
   ssh box-myproject
   ```

If you can’t copy text from the desktop to the laptop, write the block to a file, for example on a USB stick: `box ssh myproject new-key my-laptop > /run/media/me/STICK/setup`. On the laptop, run `sh setup` in the folder of that file, then delete it.

You start in the box’s home. Your projects have the same path as on the desktop, for example `cd /home/me/Code/myproject`. `scp` and `sftp` work too. `ssh -L 3000:127.0.0.1:3000 box-myproject` brings port 3000 of the box to the laptop.

**To stop it, on the desktop:** `box ssh myproject` lists the keys, `box ssh myproject remove my-laptop` removes one and ends all SSH connections to the box. `box stop` also ends them, but the laptop can connect again.

- **Keep the block secret.** Whoever has it can enter the box. The desktop doesn’t keep a copy.
- **The box doesn’t need to be running**, and it works after a reboot of the desktop.
- **When the connection ends, so do the programs you started in it.** For longer ones, use `box start` on the desktop.
- **The address of the desktop can change.** Then correct `HostName` in `~/.ssh/box-myproject.conf` on the laptop. Or use a name from the start: `new-key my-laptop --address fedora.local`.
- **Each box has its own port**, from 2201. The whole network can reach it, but only the keys get in, never a password. Don’t open it to the internet in your router, neither for IPv4 nor IPv6; use a VPN. If the desktop has a strict firewall, open the port there; Fedora Workstation allows it already.
- **The box can see what you type in it**, as in any terminal, and can change what you see. The laptop’s saved settings keep its other keys away from the box.

If the laptop has a key already, you can use that one instead: `box ssh myproject add 'ssh-ed25519 AAAAC3Nz… my-laptop'`, with the line from `~/.ssh/id_ed25519.pub` on the laptop.

The desktop needs the package `openssh-server`, which Fedora Workstation already has. Its own SSH service can stay off.

## Sharing settings between boxes

If a program keeps its settings in a folder of its own, you can link that folder into your boxes instead of setting up each one:

```sh
box link myproject ~/.config/opencode
```

- The program finds your settings at the same place in the box’s home, `~/.config/opencode`.
- When you change your settings, all linked boxes have the change. Most programs read it when they next start.
- A box can’t change your files, so any number of boxes can share a folder. It can add files of its own next to them, which only that box sees.
- If the box already had a file of the same name, the box’s one is renamed to `NAME.box-own`, and `unlink` brings it back.

**Private files stay hidden.** A box sees only files that every user of your computer may read. Programs usually make their password files private, and `link` lists those. To hide another file: `chmod 600 FILE`. To show one: `chmod 644 FILE`.

**Everything else in the folder can be read in the box, so it must not contain keys or passwords.** `link` stops if it finds something that looks like one, but it can’t recognise every kind, and it only looks when you run it. `--yes` links the folder anyway. Folders known for logins or chats are refused, such as `~/.ssh`, `~/.claude`, `~/.codex` and `~/.local/share`.

This doesn’t suit programs that change their settings files while they run, or keep logins and chats next to them, such as Claude Code and Codex. Set those up once per box.

## Example: coding agents

Agents are ordinary programs, so the same steps apply. `./extras/install-agents.sh` installs Claude Code, Codex and Antigravity for the whole system, and running it again updates them. It’s optional: you can install them any other way that a box can see (see the table above). Any other agent works too.

```sh
box create myproject
box grant myproject ~/Code/myproject
box allow myproject @claude              # a ready-made list of the websites Claude Code needs

cd ~/Code/myproject
box run myproject claude
```

| Agent | Websites | First login |
|---|---|---|
| Claude Code | `@claude` | `box run myproject claude`, then `/login` |
| Codex | `@codex` | `box run myproject codex login --device-auth` |
| Antigravity | `@antigravity` | `box run myproject agy` |
| OpenCode | `@opencode`, enough for OpenCode’s own models. For others also their provider, such as `openrouter.ai` | `box run myproject opencode auth login` |

**OpenCode** isn’t part of the install script: `sudo npm install -g @opencode/cli` and `sudo dnf install ripgrep`, which it may otherwise download from GitHub. Its settings can be the same in all boxes. Start it once outside a box first, so that it creates its settings folder:

```sh
box allow myproject @opencode openrouter.ai
box link myproject ~/.config/opencode
box run myproject opencode auth login    # paste a key; OpenRouter can limit what each key may spend
```

If a key is in `opencode.json`, for example for an MCP server, replace it with `{file:~/.my-key}`. Then create that file on your computer and in each box, otherwise OpenCode doesn’t start there:

```sh
box run myproject sh -c 'cat > ~/.my-key'    # paste the key, then Enter and Ctrl-D
```

MCP servers and plugins must also be installed where the box can see them, and need their websites allowed. Tested with OpenCode 2.7.0 and 1.19.6, but without plugins.

Codex has a sandbox of its own that can’t start in a box. Start it with `codex --sandbox danger-full-access`; the box protects you instead.

## Example: T3 Code

T3 Code controls several agents. In the box runs its server, a program that keeps running and has a port. You use it from outside, in a browser or in the T3 Code desktop app. Set up the agents as above, then:

```sh
./extras/install-t3.sh
box port myproject add 4101              # a different port for each box
cd ~/Code/myproject
box start myproject t3 serve --host myproject.localhost --port 4101 --no-browser
box run myproject t3 pair                # after a few seconds; prints the login address
```

- **Browser:** open the “Pairing URL”.
- **Desktop app:** first switch off **Settings → Environments → Local environment**. Otherwise the app can also run agents on your computer, outside any box. Then choose **Add environment** there and paste the “Pairing URL”. You can add several boxes.

In T3 Code’s settings, give Codex full access.

## Complete setup: T3 Code, all agents, all lists

Everything from the examples above in order, on a fresh computer. Delete the lines you don’t need, and use the same terminal for all steps.

**1. Install.** In the folder of this README:

```sh
sudo dnf install git gh nodejs nodejs-npm python3 python3-pip rust cargo ripgrep
./install.sh
./extras/install-t3.sh
sudo npm install -g @opencode/cli                      # OpenCode
./extras/install-agents.sh claude codex antigravity    # optional, see below
```

You can skip the last line and install the agents any other way, as long as it’s for the whole system, for example `sudo npm install -g @openai/codex`. The makers’ own install scripts usually put them in your home folder, where a box can’t see them. To check: `command -v claude codex agy opencode` must not show a path in your home folder.

**2. Make the box.** Change the first three lines:

```sh
BOX=myproject
FOLDER=~/Code/myproject                  # must exist
PORT=4101                                # a different one for each box

box create $BOX
box grant $BOX "$FOLDER"

box allow $BOX @claude                   # Claude Code
box allow $BOX @codex                    # Codex
box allow $BOX @antigravity              # Antigravity
box allow $BOX @opencode openrouter.ai   # OpenCode with OpenRouter
box allow $BOX @github                   # Git over HTTPS, and gh
box allow $BOX @npm                      # npm install
box allow $BOX @python                   # pip install
box allow $BOX @rust                     # cargo and rustup
box allow $BOX @playwright               # test browsers for Playwright

box link $BOX ~/.config/opencode         # your OpenCode settings; start it once outside first
box port $BOX add $PORT
box check $BOX                           # every line should say “ok”
```

**3. Log in.** One line at a time, because each one asks you something:

```sh
cd "$FOLDER"
box run $BOX claude                      # type /login, then quit
box run $BOX codex login --device-auth
box run $BOX agy                         # choose Google, then quit
box run $BOX opencode auth login         # choose OpenRouter, paste a key for this box
box run $BOX gh auth login               # choose HTTPS, paste a token limited to this project
```

**4. Start T3 Code:**

```sh
box start $BOX t3 serve --host $BOX.localhost --port $PORT --no-browser
until box run $BOX t3 pair 2>/dev/null; do sleep 2; done    # repeats until T3 Code is ready
```

Open the “Pairing URL” it prints, in a browser or in the [desktop app](#example-t3-code). In T3 Code’s settings, give Codex full access.

**Only for Playwright:** its Chromium comes from a Google address where anyone can receive data, so allow that just for the download:

```sh
box allow $BOX storage.googleapis.com
box run $BOX npx playwright install chromium
box deny $BOX storage.googleapis.com
```

## All commands

| Command | What it does |
|---|---|
| `box create BOX` | Make an empty box. |
| `box remove BOX --yes` | Delete it with its logins and settings. Your project folders stay. |
| `box list` | Show all boxes and what they may do. |
| **Access** | |
| `box grant BOX FOLDER [--ro]` | Let it see and change a folder, or only read it with `--ro`. |
| `box revoke BOX FOLDER` | Take the folder away. This restarts the box, because programs could keep files open. |
| `box link BOX FOLDER` | Share a settings folder from your home, read-only. |
| `box unlink BOX FOLDER` | Stop sharing it. This restarts the box. |
| `box allow BOX WEBSITE…` | Let it reach websites. `example.com` is only that name, `*.example.com` its subdomains. |
| `box deny BOX WEBSITE…` | Take them away, and cut open connections. |
| `box net BOX open` / `locked` | Allow all public websites for a while / only the allowed ones again. |
| `box log BOX [-f]` | Show blocked and used websites, when, and how much was sent. `OK` appears when a connection ends. |
| `box log BOX --clear` | Start with an empty log. Older lines stay in the system log. |
| `box port BOX add` / `remove PORT` | Open or close a port of the box on this computer. |
| `box ssh BOX new-key NAME` | Let your laptop [connect straight into the box](#connecting-from-your-laptop): make a key and show how to save it there. |
| `box ssh BOX add KEY` | The same with a public key the laptop already has. |
| `box ssh BOX` / `remove NAME` | Show which keys may connect / stop one. |
| **Running** | |
| `box run BOX COMMAND…` | Run a command in the current folder. With `--background`, don’t wait for it. |
| `box shell BOX` | Open a terminal. |
| `box start BOX [COMMAND…]` | Keep a command running, also after a reboot. |
| `box stop BOX [JOB]` | End everything in the box, or one background job. |
| `box restart BOX` | End everything in the box, SSH connections too, then run the command of `box start` again. |
| `box jobs BOX`, `box output BOX [JOB]` | Show what is running, and what it printed. |
| `box check BOX` | Try to break out, and report what was possible. |

Names with `@` are ready-made lists of websites, nothing more: `@claude` `@codex` `@antigravity` `@opencode` `@github` `@npm` `@python` `@rust` `@playwright`. They are plain text files in [share/presets](share/presets), and you can add your own: put a file there and run `./install.sh` again.

## How it works

```
 your computer                          box “myproject”
                                        (Unix user agentsandbox-myproject)
┌───────────────────────┐              ┌─────────────────────────────────────┐
│ /usr, /opt            │─ read only ─▶│ /usr, /opt                          │
│ ~/Code/myproject      │─ grant ─────▶│ the same path                       │
│ ~/.config/opencode    │─ link ──────▶│ same place in its home, read only   │
│ ~/.ssh, other files   │              │ (do not exist)                      │
│                       │              │ /home/agent: its own home           │
│ your browser          │─ port ──────▶│ any program                         │
│ entrance for SSH      │─ ssh ───────▶│ its own SSH server                  │
└───────────────────────┘              └──────────────────┬──────────────────┘
                                                          │ only way out
              allowed websites ◀── HTTPS ─ website filter ┘
```

**Folders are granted by mounting, not by permissions.** A box starts with an almost empty file system: the system’s programs, read-only, a few settings, and a home of its own. `grant` mounts your folder into it under the same path, also while it runs. What you haven’t granted isn’t forbidden there, it doesn’t exist. `link` does the same read-only, and puts links to the files in the box’s home. There, your files seem to belong to nobody, so the kernel shows the box only those that everybody may read.

**Each box is its own Unix user**, without a password or login. The mount translates ownership: inside, your files seem to belong to the box’s user; on disk they stay yours, including new files. So agentsandbox never changes permissions or owners in your projects. The user is a second wall: a program that got out of its box would still not be you, and boxes can’t touch each other.

**The network is a single door.** A box has no network connection at all. A small filter outside it reads the name of each requested site and connects only if it is allowed. It never connects to this computer or your home network, and never looks up blocked names. If it fails, nothing gets through. No firewall such as OpenSnitch is needed.

**SSH ends inside the box.** A small relay outside the box takes each connection and passes it to an SSH server inside, which runs as the box’s user. So even a hole in that server would only lead into the box. Each connection has a server of its own, which programs elsewhere in the box can’t reach or replace, and the box never holds the network connection itself. This is separate from the computer’s own SSH server.

**Everything else is closed.** No admin rights, no new privileges, no namespaces, filtered system calls, no access to the desktop, D-Bus or Docker. Each box has a made-up machine ID and host name. Serial numbers, disks, security chip, network hardware and programs outside the box are hidden.

**systemd does the work.** One file, `systemd/agentsandbox@.service`, defines the sandbox for all commands. `box` itself only runs when you call it; it needs `sudo` to mount folders and start boxes. SELinux can stay on, see [below](#how-is-this-different-from-selinux).

| Where | What |
|---|---|
| `/etc/agentsandbox/BOX.json` | Folders, links, websites, ports, SSH keys and the command of `box start` |
| `/var/lib/agentsandbox/BOX/home` | The box’s home, with its logins and settings |
| `/usr/local/libexec/agentsandbox/gate` | The website filter |

## What it does not stop

- **Data leaving through allowed websites.** An agent can send anything it sees to its own provider. GitHub, npm and Google addresses let anyone receive data; `allow` warns about these.
- **Pages from a box in your normal browser**, or in a browser tab of the T3 Code desktop app. Their code runs outside the box and can send data to any website. This window can only open boxes (`sudo dnf install chromium` first):

  ```sh
  chromium-browser --user-data-dir="$HOME/.config/agentsandbox-browser" \
    --proxy-server=http://127.0.0.1:9 --webrtc-ip-handling-policy=disable_non_proxied_udp \
    http://myproject.localhost:4101
  ```

- **Agents’ account features.** Claude connectors (mail, documents) run on Anthropic’s servers. Turn them off, or use a separate account. Limit GitHub tokens to the project.
- **You running the agent’s work.** Git hooks, build scripts and editor settings in a project run with your rights if you start them outside. Use `box run`.
- **Tricks in terminal output.** `run` and `shell` show a program’s output as it is.
- **Piped commands after a closed window.** If a script, not your shell, started `box run … | …`, closing the window can leave the command running in its box. `box jobs` shows it, `box stop BOX` ends it.
- **Sockets in granted folders.** If a program outside keeps a socket in a folder that a box can see, the box can talk to that program, even with `--ro`.
- **Commands in the same box** can reach each other’s files. Use one box per project.
- **Everything about the computer.** Processor, memory, kernel version, time zone and disk volume names stay visible.
- **Kernel bugs, and heavy use of processor or memory.**

## Tests

```sh
tests/run.sh                               # all, about 2 minutes, needs Docker and internet
tests/run.sh files|net|life|cmds|link|ssh|reboot  # one suite
```

They run on Fedora 45 in a privileged container, where SELinux is off. Before a release, also run `tests/suite.sh` in a virtual machine with SELinux on: some bugs only show there. Not covered: a graphical desktop, and agents that are logged in. Run `box check` on the real computer.

## How is this different from SELinux?

SELinux is a part of the Linux kernel that Fedora turns on by default. It gives every program and every file a label, and rules say which program labels may use which file labels. It mainly protects the *system* from its services: a hacked web server can’t read your home folder.

It doesn’t protect *your files* from *your programs*. On a normal Fedora desktop, everything you start yourself, including a coding agent, runs with a label that SELinux hardly restricts.

| | SELinux | agentsandbox |
|---|---|---|
| **Basic idea** | Everything is there, rules forbid access | Only what you granted is there |
| **Made for** | Rules for the whole system, usually written by the distribution | One box per project, set up by you |
| **Giving access to a folder** | Write rules and change the labels of the files | `box grant`, also while a program runs |
| **Websites** | Knows ports and network labels, but not website names | Allows single websites by name |
| **If a program gets around it** | It needs a hole in the kernel or in the rules | It needs a hole in the kernel, systemd or `box` |

You could write SELinux rules that lock up an agent, but they would be a lot of work for each project, and you’d still need a website filter.

**Use both.** Leave SELinux on: it keeps protecting the rest of the system, and agentsandbox doesn’t replace it. agentsandbox has no SELinux rules of its own yet. They could become a second wall around each box.

## License

Copyright 2026 Yanone. agentsandbox is free software under the [GNU General Public License](LICENSE), version 3 or any later version. It comes without any warranty. Programs you run in a box aren’t affected by this license.
