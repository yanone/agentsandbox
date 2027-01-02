#!/bin/bash
# Copyright 2026 Yanone
# SPDX-License-Identifier: GPL-3.0-or-later
# Runs as root inside the test container. Suites: files net life cmds link ssh
# Needs internet access for the net suite.
cd /
pass=0 fail=0
ok() { # description, command...
    local what=$1; shift
    if out=$("$@" 2>&1); then pass=$((pass + 1)); echo "ok   $what"
    else fail=$((fail + 1)); echo "FAIL $what"; printf '%s\n' "$out" | tail -5 | sed 's/^/     /'; fi
}
no() { local what=$1; shift; ok "$what" bash -c '! "$@"' _ "$@"; }
me() { runuser -u tester -- env HOME=/home/tester "$@"; }
ab() { me box "$@"; }
# in BOX 'script'
in_() { local b=$1; shift; ab run "$b" bash -c "$1"; }
export -f me ab in_
until_ok() { for _ in $(seq 60); do "$@" >/dev/null 2>&1 && return; sleep .25; done; "$@"; }
export -f until_ok
P=/home/tester/proj
# T3 Code is the example of a real program that keeps running.
t3() { ab start "$1" t3 serve --host "$1.localhost" --port "$2" --no-browser; }
export -f t3

setup() {
    me bash -c 'cd ~; mkdir -p proj/sub ro .ssh private outer/inner; echo hi >proj/a; echo r >ro/r
        echo KEY >.ssh/id; echo PRIVATE >private/p; ln -s ~/private/p proj/link'
    runuser -u other -- mkdir -p /home/other/theirs; chmod 755 /home/other
    echo root >$P/rootonly; chmod 600 $P/rootonly
    ab create demo >/dev/null; ab port demo add 4101 >/dev/null; ab allow demo @claude >/dev/null; ab create two >/dev/null
    ab grant demo $P >/dev/null; ab grant demo --ro /home/tester/ro >/dev/null
    in_ demo 'mkdir -p ~/w'
    t3 demo 4101 >/dev/null; ab stop demo >/dev/null
}

files() {
    echo "== files"
    ok "check passes" ab check demo
    ab run demo bash -c 'echo SHARED >/tmp/t; sleep 20' >/dev/null 2>&1 & sleep 1.5
    no "boxes do not share /tmp" in_ two 'cat /tmp/t'
    no "and it is not mine either" grep -s SHARED /tmp/t
    ok "/run belongs to the system" bash -c '[ -z "$(in_ demo "find /run -writable ! -type l 2>/dev/null")" ]'
    ok "reads a granted folder" in_ demo "grep hi $P/a"
    ok "writes, and the file belongs to me" bash -c "in_ demo 'echo n >$P/new' && [ \$(stat -c %U $P/new) = tester ]"
    no "read-only folder cannot be written" in_ demo "echo x >/home/tester/ro/x"
    no "private folder is missing" in_ demo "ls /home/tester/private"
    no ".ssh is missing" in_ demo "ls /home/tester/.ssh"
    no "a link out of the project leads nowhere" in_ demo "cat $P/link"
    no "root-only file in the project stays closed" in_ demo "cat $P/rootonly"
    no "box two does not see box demo's project" in_ two "ls $P"
    in_ demo 'echo token >~/login' ; no "box two does not see box demo's home" in_ two 'cat ~/login'
    ok "a box keeps its own home" in_ demo 'grep token ~/login'
    no "other people on the computer cannot get in from the side" runuser -u other -- ls /var/lib/agentsandbox/demo/root
    no "refuses the whole home" ab grant two /home/tester
    no "refuses /home" ab grant two /home
    no "refuses .ssh" ab grant two /home/tester/.ssh
    no "refuses .ssh through a link" bash -c 'me ln -sfn /home/tester/.ssh /home/tester/l; ab grant two /home/tester/l'
    no "refuses /etc" ab grant two /etc
    no "refuses /" ab grant two /
    no "refuses somebody else's folder" ab grant two /home/other/theirs
    no "refuses a folder another box has" ab grant two $P/sub
    no "refuses a bad box name" ab create ../x
    no "refuses a missing folder" ab grant two /home/tester/nope

    local odd="/home/tester/日本 \\040 ä"; me mkdir "$odd"; me touch "$odd/f"
    ok "odd folder names: grant" bash -c 'ab grant two "$1" && ab run two ls "$1/f"' _ "$odd"
    ok "odd folder names: revoke" bash -c 'ab revoke two "$1" && ! ab run two ls "$1"' _ "$odd"
    no "cannot leave setuid programs behind" in_ demo "cp /usr/bin/id $P/s; chmod 4755 $P/s"
    no "cannot leave setgid programs behind" in_ demo "cp /usr/bin/id $P/s; chmod 2755 $P/s"

    echo "== live changes, seen by a detached grandchild"
    ab start demo >/dev/null
    ab run demo bash -c "setsid bash -c '
        exec 9<$P/a; cd $P/sub
        while sleep .2; do
            cat /home/tester/late/f >~/w/late 2>/dev/null
            cat /proc/self/fd/9 >~/w/fd 2>/dev/null; date +%s%N >~/w/beat
        done' >/dev/null 2>&1 & sleep 600" >/dev/null 2>&1 &
    until_ok in_ demo 'test -s ~/w/beat'
    me bash -c 'mkdir -p ~/late; echo LATE >~/late/f'
    ab grant demo /home/tester/late >/dev/null
    ok "a new grant shows up in running processes" until_ok in_ demo 'grep LATE ~/w/late'
    ab revoke demo $P >/dev/null
    in_ demo 'cat ~/w/beat' >/tmp/b1; sleep .6; in_ demo 'cat ~/w/beat' >/tmp/b2
    ok "revoke ends processes that still hold files open" cmp /tmp/b1 /tmp/b2
    no "the revoked folder is gone" in_ demo "ls $P/a"
    ok "revoke starts the server again" until_ok systemctl is-active agentsandbox@demo.service
    ok "my files are still there" grep hi $P/a

    echo "== swapped path"
    ab grant two /home/tester/outer/inner >/dev/null; ab stop two >/dev/null
    systemctl stop agentsandbox-prep@two.service agentsandbox-gate@two.socket
    me bash -c 'cd ~; rmdir outer/inner; ln -s ~/private outer/inner'
    no "a folder swapped for a link is not followed" in_ two 'cat /home/tester/outer/inner/p'
    ab grant demo $P >/dev/null
}

code() { echo "curl -sS -m 12 -o /dev/null -w '%{http_code}' $*"; }
net() {
    echo "== network"
    ab start demo >/dev/null
    ok "allowed domain works" in_ demo "[ \$($(code https://api.anthropic.com/)) != 000 ]"
    no "other domain is blocked" in_ demo "$(code https://example.com/)"
    no "blocked name on the gate's address is blocked" in_ demo "$(code --resolve example.com:443:198.18.0.1 https://example.com/)"
    no "no TLS name, no way out" in_ demo "$(code -k https://198.18.0.1/)"
    no "direct address is unreachable" in_ demo "$(code -k https://1.1.1.1/)"
    no "IPv6 is unreachable" in_ demo "$(code -k 'https://[2606:4700:4700::1111]/')"
    no "public DNS is unreachable" in_ demo 'python3 -c "
import socket; s=socket.socket(2,2); s.settimeout(2); s.sendto(b\"x\"*20,(\"8.8.8.8\",53)); s.recv(9)"'
    no "a name with smuggled data is not looked up" in_ demo 'getent hosts c2VjcmV0.example.com'
    ok "blocked names are in the log" bash -c 'box log demo | grep "BLOCK example.com"'
    ok "log lines start with the local time" bash -c 'box log demo | tail -1 | grep -E "^$(date +%Y-%m-%d) [0-9:]{8}  [A-Z]+ "'
    ok "used domains are in the log" bash -c 'box log demo | grep "OK api.anthropic.com sent="'

    ab run demo bash -c 'while sleep .3; do curl -sS -m 5 -o /dev/null https://example.com/ && touch ~/w/net; done' >/dev/null 2>&1 &
    sleep 1; ab allow demo example.com >/dev/null
    ok "allow works in a running process" until_ok in_ demo 'test -e ~/w/net'
    ok "http is redirected to https" in_ demo 'curl -sSI -m 8 http://example.com/x | grep -i "location: https://example.com/x"'
    # A long connection must end when its domain is taken away.
    ab run demo bash -c 'sleep 60 | { openssl s_client -quiet -connect example.com:443 -servername example.com; date >~/w/cut; }' >/dev/null 2>&1 &
    sleep 2; no "connection is open" in_ demo 'test -e ~/w/cut'
    # A half-open connection must not get in the way of cutting the others.
    ab run demo python3 -c 'import socket,time; s=socket.create_connection(("198.18.0.1",443)); time.sleep(60)' >/dev/null 2>&1 &
    sleep 2; ab deny demo example.com >/dev/null
    ok "deny cuts open connections" bash -c 'until box log demo | grep "CUT example.com"; do sleep .2; ((n++ < 40)) || exit 1; done'
    ok "and the program notices" until_ok in_ demo 'test -e ~/w/cut'
    no "deny blocks again" in_ demo "$(code https://example.com/)"

    echo "127.0.0.1 inner.example.net" >>/etc/hosts
    ab allow demo inner.example.net >/dev/null
    python3 -m http.server 443 --bind 127.0.0.1 >/dev/null 2>&1 & srv=$!
    no "a name that points at this computer is refused" in_ demo "$(code -k https://inner.example.net/)"
    ok "and logged" bash -c 'box log demo | grep "BLOCK inner.example.net (no public address)"'
    # Home networks with IPv6 have public addresses.
    ip addr add 2a02:810a:1234::5/64 dev eth0 nodad 2>/dev/null; ip addr add 11.22.33.44/32 dev lo
    printf '2a02:810a:1234::5 v6.example.net\n11.22.33.44 v4.example.net\n' >>/etc/hosts
    ab allow demo v6.example.net v4.example.net >/dev/null
    no "this computer's public IPv6 address is refused" in_ demo "$(code -k https://v6.example.net/)"
    no "this computer's public IPv4 address is refused" in_ demo "$(code -k https://v4.example.net/)"
    ok "and logged" bash -c 'box log demo | grep "BLOCK v4.example.net (no public address)"'
    python3 -m http.server 9911 --bind 127.0.0.1 >/dev/null 2>&1 & srv2=$!
    sleep .5; no "services on this computer are unreachable" in_ demo "$(code http://127.0.0.1:9911/)"
    kill $srv $srv2; ab deny demo inner.example.net >/dev/null
    in_ demo "$(code https://afterwards.example.com/)" >/dev/null 2>&1
    ab stop demo >/dev/null; ab log demo --clear >/dev/null  # An earlier test still runs a loop.
    ok "a cleared log is empty" bash -c '[ -z "$(ab log demo)" ]'
    no "new lines are still logged" in_ demo "$(code https://afterwards.example.com/)"
    ok "and only those are shown" bash -c 'o=$(ab log demo) && grep "BLOCK afterwards.example.com" <<<"$o" && [ "$(wc -l <<<"$o")" = 1 ]'
    ok "following shows them too" bash -c 'timeout 3 box log demo -f | grep "BLOCK afterwards.example.com"'

    ab net demo open >/dev/null; ok "open mode reaches any website" in_ demo "$(code https://example.org/)"
    no "open mode still refuses private addresses" in_ demo "$(code -k https://inner.example.net/)"
    ab net demo locked >/dev/null; no "locked again" in_ demo "$(code https://example.org/)"
    ab remove two --yes >/dev/null; ab create two >/dev/null; in_ two "$(code https://second.example.com/)" >/dev/null 2>&1
    ab remove two --yes >/dev/null; ab create two >/dev/null
    ok "a new box does not show the log of an old one" bash -c '[ -z "$(ab log two)" ]'
    no "refuses *.com" ab allow demo '*.com'
    no "refuses a line break in a domain" ab allow demo $'a.com\nb.com'

    ab port demo add 8123 >/dev/null
    ab run demo python3 -m http.server 8123 --bind 127.0.0.1 --directory $P/sub >/dev/null 2>&1 &
    ok "dev server in the box is reachable from here" until_ok curl -sSf -m 3 http://127.0.0.1:8123/
    no "but not from the other box" in_ two "$(code http://127.0.0.1:8123/)"
    ab port demo remove 8123 >/dev/null; no "closed port is closed" curl -sS -m 3 http://127.0.0.1:8123/
}

life() {
    echo "== T3 Code and lifecycle"
    ab start demo >/dev/null
    ok "T3 Code answers" until_ok curl -sSf -m 3 http://127.0.0.1:4101/
    ok "under its own name" curl -sSf -m 3 --resolve demo.localhost:4101:127.0.0.1 http://demo.localhost:4101/
    ok "listens on this computer only" bash -c '! ss -Hltn | grep -E ":4101" | grep -v 127.0.0.1'
    no "box two cannot reach box demo's T3 Code" in_ two "$(code http://127.0.0.1:4101/)"
    ok "a second command talks to the first" bash -c 'ab run demo t3 pair | grep "^Pairing URL: http://demo.localhost:4101/"'
    ok "sandbox of the server equals the shell's" bash -c '
        p=$(systemctl show -P MainPID agentsandbox@demo); c=$(pgrep -P $p | head -1)
        for x in $p $c; do grep -q "Seccomp:.2" /proc/$x/status && grep -q "CapBnd:.0000000000000000" /proc/$x/status &&
            [ $(stat -c %U /proc/$x) = agentsandbox-demo ] && ! test -e /proc/$x/root/home/tester/private; done'
    in_ demo "$(code https://api.anthropic.com/)" >/dev/null
    ok "an update restarts the website filter, but not the programs" bash -c '
        pids() { systemctl show -P MainPID "agentsandbox-gate@demo" "agentsandbox@demo" | xargs; }
        read -r g1 p1 <<<"$(pids)"; /src/install.sh && read -r g2 p2 <<<"$(pids)"
        echo "$g1 $p1, then $g2 $p2"; [ "$g1" != 0 ] && [ "$g2" != 0 ] && [ "$g1" != "$g2" ] && [ "$p1" = "$p2" ]'
    ok "and websites still work" in_ demo "[ \$($(code https://api.anthropic.com/)) != 000 ]"
    # Orphans must be collected, not pile up.
    ab run demo bash -c 'for i in 1 2 3 4 5; do (setsid sleep .1 &) ; done; sleep 1; ! ps -eo stat | grep Z' >/dev/null
    ok "no zombies" test $? = 0
    kill -9 "$(systemctl show -P MainPID agentsandbox@demo)"
    ok "comes back after a crash" bash -c 'sleep 3; until_ok curl -sSf -m 3 http://127.0.0.1:4101/'
    ab run demo sleep 778 >/dev/null 2>&1 & sleep 1
    ok "restart runs the command again" bash -c '
        p() { systemctl show -P MainPID agentsandbox@demo; }
        a=$(p); ab restart demo && b=$(p); echo "$a, then $b"; [ "$a" != 0 ] && [ "$b" != 0 ] && [ "$a" != "$b" ]'
    no "restart ends other commands" pgrep -f 'sleep 77[8]'
    ok "T3 Code answers after a restart" until_ok curl -sSf -m 3 http://127.0.0.1:4101/
    ok "restart keeps it on after a reboot" systemctl is-enabled agentsandbox@demo
    ab run two sleep 779 >/dev/null 2>&1 & sleep 1
    no "restart needs a command of start" ab restart two
    ok "and then ends nothing" pgrep -f 'sleep 77[9]'
    ab stop two >/dev/null
    ab run demo sleep 777 >/dev/null 2>&1 & sleep 1
    ab stop demo >/dev/null; sleep 1; no "stop ends shells too" pgrep -f 'sleep 77[7]'
    no "stopped server is gone" curl -sS -m 3 http://127.0.0.1:4101/
    ok "restart starts a stopped box" bash -c 'ab restart demo && until_ok curl -sSf -m 3 http://127.0.0.1:4101/'
    ab grant demo /home/tester/private >/dev/null
    no "remove asks first" ab remove demo
    ok "remove" ab remove demo --yes
    ok "remove keeps my project" grep hi $P/a
    ok "remove keeps a folder that was still granted" grep PRIVATE /home/tester/private/p
    ok "remove leaves nothing behind" bash -c '! ls -d /var/lib/agentsandbox/demo /etc/agentsandbox/demo.json /etc/systemd/system/*demo* 2>/dev/null && ! getent passwd agentsandbox-demo'
    ok "the other box still works" in_ two true
}

link() {
    echo "== linked settings"
    S=/home/tester/.config/prog; I=/home/agent/.config/prog; export S I
    me bash -c 'mkdir -p ~/.config/prog/sub ~/.config/keys ~/.config/gh ~/.config/own ~/.local/share/prog ~/.ssh
        echo "{\"model\":\"one\",\"apiKey\":\"{file:~/.key}\",\"a\":\"Bearer {env:TOKEN}\"}" >~/.config/prog/conf
        echo "{\"password\":\"abcdefgh12345678ZZZZ\"}" >~/.config/prog/secret; chmod 600 ~/.config/prog/secret
        echo deep >~/.config/prog/sub/secret; chmod 600 ~/.config/prog/sub/secret; echo deep >~/.config/prog/sub/ok; ln -s ~/private/p ~/.config/prog/away; ln -s conf ~/.config/prog/near
        echo "{\"Authorization\": \"Bearer abcdefgh12345678ZZZZ\"}" >~/.config/keys/conf'
    ok "link, and links that lead out are named" bash -c 'o=$(ab link demo $S) && grep "$S/away" <<<"$o" && ! grep near <<<"$o"'
    ok "a program finds it in its own home" in_ demo 'grep one ~/.config/prog/conf'
    ok "a second box can share it" bash -c 'ab link two $S && in_ two "grep one ~/.config/prog/conf"'
    ok "changes show up" bash -c 'me sed -i s/one/changed/ $S/conf; in_ demo "grep changed ~/.config/prog/conf" && in_ two "grep changed ~/.config/prog/conf"'
    no "cannot be changed" in_ demo 'echo x >>~/.config/prog/conf'
    ok "private files are named, and stay hidden" bash -c 'o=$(ab link demo $S) && grep "$S/secret" <<<"$o" && grep "$S/sub/secret" <<<"$o"
        ! in_ demo "cat ~/.config/prog/secret" && ! in_ demo "cat $S/secret" && ! in_ demo "cat $S/sub/secret" && in_ demo "cat ~/.config/prog/sub/ok"'
    ok "also when they are written again" bash -c 'me bash -c "cd ~/.config/prog; umask 077; echo NEW >t; mv t secret"; ! in_ demo "grep NEW $S/secret"'
    ok "and they were readable for me" me grep NEW $S/secret
    ok "the box can add files of its own" bash -c 'in_ demo "echo own >~/.config/prog/secret; echo x >~/.config/prog/new" && ! ls $S/new && me grep NEW $S/secret'
    ok "new files of mine show up with the next command" bash -c 'me touch $S/later; in_ demo "ls ~/.config/prog/later"; r=$?; me rm $S/later; ! in_ demo "ls ~/.config/prog/ | grep later" && exit $r'
    no "nor by its other name" in_ demo "echo x >$S/new"
    no "nor deleted" in_ demo "rm -f $S/near"
    no "nor its permissions" in_ demo 'chmod 777 ~/.config/prog/conf'
    ok "the rest of .config belongs to the box" in_ demo 'echo x >~/.config/mine'
    no "a link out of it leads nowhere" in_ demo 'cat ~/.config/prog/away'
    no "the rest of my .config is missing" in_ demo 'ls /home/tester/.config/keys'
    ok "check passes" ab check demo
    ok "list shows it" bash -c 'ab list | grep "link     ~/.config/prog (read only)"'
    ok "linking twice is fine" ab link demo $S
    in_ demo 'rm -r ~/.config/prog; echo box >~/.config/prog.txt'
    ok "and repairs a link the box deleted" in_ demo "cat ~/.config/prog/conf"

    ok "keys are found, but not shown" bash -c 'o=$(ab link demo /home/tester/.config/keys 2>&1); [ $? = 1 ] && grep "keys/conf, line 1" <<<"$o" && ! grep abcdefgh <<<"$o"'
    no "and stay out of the box" in_ demo 'ls ~/.config/keys/ || ls /home/tester/.config/keys'
    ok "--yes links them anyway" bash -c 'ab link demo /home/tester/.config/keys --yes && ab unlink demo /home/tester/.config/keys'
    for d in .ssh .config .config/gh .local .local/share/prog . ..; do no "refuses ~/$d" ab link demo "/home/tester/$d" --yes; done
    no "refuses /etc" ab link demo /etc --yes
    no "refuses a private folder under another name" bash -c 'me ln -sfn /home/tester/.ssh /home/tester/.config/x; ab link demo /home/tester/.config/x --yes'
    me bash -c 'cd ~; mkdir -p dot/claude .config/door .config/repo/.git; ln -s ~/dot/claude .claude
        python3 -c "import socket;socket.socket(socket.AF_UNIX).bind(\".config/door/s\")"
        echo "url = https://ghp_abcdefghijklmnop1234@github.com/x" >.config/repo/.git/config'
    no "refuses a private folder that is kept elsewhere" ab link demo /home/tester/dot/claude --yes
    no "and the folder around it" ab link demo /home/tester/dot --yes
    ok "refuses a folder with a socket in it" bash -c 'ab link demo /home/tester/.config/door --yes 2>&1 | grep "door/s"'
    ok "finds a key in a Git address" bash -c 'ab link demo /home/tester/.config/repo 2>&1 | grep "config, line 1"'
    in_ demo "ln -s /home/tester/private $P/swapped"
    no "a box cannot redirect a later link" ab link two $P/swapped --yes
    ok "a replaced folder is noticed" bash -c 'me mv $S $S.old; me mkdir $S; ab link demo $S 2>&1 | grep "First: box unlink"; r=$?; me rmdir $S; me mv $S.old $S; exit $r'
    ok "a folder missing at the start can be linked again" bash -c 'ab stop two; systemctl stop agentsandbox-prep@two; me mv $S $S.old
        ab run two true; me mv $S.old $S; ab link two $S && in_ two "cat ~/.config/prog/conf"'
    me bash -c 'mkdir -p ~/.config/closed; chmod 700 ~/.config/closed'
    ok "explains a folder that only I may open" bash -c 'ab link demo /home/tester/.config/closed 2>&1 | grep "chmod o+rx"'
    me bash -c 'mkdir -p ~/.config/part/sub; chmod 711 ~/.config/part/sub; echo x >~/.config/part/sub/auth.json'
    ok "looks into folders that only hide their list" bash -c 'ab link demo /home/tester/.config/part 2>&1 | grep "sub/auth.json"'
    no "refuses a file" ab link demo $S/conf
    no "refuses a folder inside a linked one" ab link demo $S/sub
    no "refuses a folder that a box may change" ab link two $P/sub
    me mkdir -p /home/tester/plain; ab link two /home/tester/plain >/dev/null
    no "and granting one that is linked" ab grant demo /home/tester/plain
    ok "a folder kept elsewhere appears under its short name" bash -c 'me mkdir -p /home/tester/dot/a; me touch /home/tester/dot/a/f
        me ln -sfn /home/tester/dot/a /home/tester/.config/a; ab link demo /home/tester/.config/a && in_ demo "ls ~/.config/a/f" &&
        ab unlink demo /home/tester/.config/a && ! in_ demo "ls -d ~/.config/a"'

    in_ demo 'mkdir -p ~/.config/own; echo box >~/.config/own/f'; me bash -c 'echo mine >~/.config/own/f'
    ab link demo /home/tester/.config/own >/dev/null
    ok "the box's own version of a file steps aside" in_ demo 'grep mine ~/.config/own/f'
    in_ demo 'cd ~/.config/own; echo other >t; mv t f'; for _ in 1 2 3 4; do ab run demo true & done; wait
    ok "also if the box replaces the link, and several commands start" in_ demo 'grep mine ~/.config/own/f'
    ok "and comes back" bash -c 'ab unlink demo /home/tester/.config/own; in_ demo "grep box ~/.config/own/f"'
    # Full disk: the settings of the boxes are on a tiny, full one for a moment.
    ab stop demo >/dev/null; cp -a /etc/agentsandbox /tmp/conf; mount -t tmpfs -o size=64k none /etc/agentsandbox
    cp -a /tmp/conf/. /etc/agentsandbox/; cat /dev/zero >/etc/agentsandbox/fill 2>/dev/null
    ok "a full disk does not keep the folder in the box" bash -c 'ab unlink demo $S 2>&1 | grep "could not be saved" && ! ls -d /var/lib/agentsandbox/demo/root$S'
    no "and a link that cannot be saved is undone" ab link demo /home/tester/.config/own
    ok "completely" bash -c '! grep -r config/own /proc/self/mountinfo && [ -z "$(ls /etc/agentsandbox/*.tmp 2>/dev/null)" ]'
    umount /etc/agentsandbox; systemctl stop agentsandbox-prep@demo
    # An update must reach all boxes, even if one has broken its links.
    ab run two sleep 556 >/dev/null 2>&1 & ab link two $S >/dev/null; in_ demo 'rm -r ~/.config/prog; ln -s /tmp ~/.config/prog'
    umount /var/lib/agentsandbox/two/root$S; u=$(id -u tester); b=$(id -u agentsandbox-two)
    mount --bind -o "ro,X-mount.idmap=u:$u:$b:1 g:$(id -g tester):$(id -g agentsandbox-two):1" $S /var/lib/agentsandbox/two/root$S
    ok "before the update, private files are visible" in_ two "cat $S/secret"
    ok "the update runs through" /src/install.sh
    no "and hides them" in_ two "cat $S/secret"
    no "also from programs that were running" pgrep -f 'sleep 55[6]'
    in_ demo 'rm ~/.config/prog'
    # A box that wants the computer to write somewhere else.
    in_ demo "mv ~/.config ~/c; ln -s $P ~/.config"
    no "a prepared link in the box's home is not followed" ab link demo /home/tester/.config/own
    ok "nothing was written there" bash -c "! ls -d $P/own"
    ok "unlink still takes the folder away" bash -c 'ab unlink demo $S; ! in_ demo "ls $S/conf"'
    in_ demo 'rm ~/.config; mv ~/c ~/.config'

    ab run two bash -c 'exec 9<~/.config/prog/conf; sleep 555' >/dev/null 2>&1 & sleep 1
    ab unlink two $S >/dev/null
    no "unlink ends programs that hold files open" pgrep -f 'sleep 55[5]'
    no "and the folder is gone" in_ two "ls ~/.config/prog || ls $S"
    no "unlink needs a linked folder" ab unlink two $S
    python3 -c 'import json; p="/etc/agentsandbox/demo.json"; c=json.load(open(p)); del c["links"]; json.dump(c, open(p, "w"))'
    ok "a box from before links existed still works" bash -c 'ab list && ab link demo $S && in_ demo "cat ~/.config/prog/conf"'
    ok "remove a box with a link" ab remove demo --yes
    ok "my settings are intact" bash -c 'grep changed $S/conf && test -d $S/sub'
}

# Any command, without T3 Code. Box two starts nothing by itself.
cmds() {
    echo "== any command"
    Q=/home/tester/other; me mkdir -p $Q/sub; ab grant two $Q >/dev/null
    ok "a new box reaches no website" bash -c "! in_ two '$(code https://api.anthropic.com/)'"
    no "start needs a command the first time" ab start two
    ok "starts in the current folder" bash -c "cd $Q/sub && [ \"\$(ab run two pwd)\" = $Q/sub ]"
    ok "or in the box's home" bash -c 'cd /home/tester/private && [ "$(ab run two pwd)" = /home/agent ]'
    # shellcheck disable=SC2016
    ok "arguments arrive unchanged" bash -c '[ "$(ab run two printf "%s|" "a  b" "\$HOME" %n "x;y" "" -- --background "é\"")" = "a  b|\$HOME|%n|x;y||--|--background|é\"|" ]'
    ok "a leading -- is fine too" ab run two -- true
    ok "exit code comes back" bash -c 'ab run two sh -c "exit 7"; [ $? = 7 ]'
    ok "input and output can be piped" bash -c '[ "$(echo abc | ab run two tr a-c A-C)" = ABC ]'
    ok "output can go to a file" bash -c 'me bash -c "box run two seq 100000 >~/out" && me bash -c "seq 100000 | cmp - ~/out"'
    ok "input can come from a file" bash -c '[ "$(me bash -c "box run two md5sum <~/out")" = "$(md5sum </home/tester/out)" ]'
    ok "output that another program holds open does not block" timeout 60 bash -c 'ab run two python3 -c "
import socket,time,os
s=socket.socket(socket.AF_UNIX); s.bind(os.path.expanduser(\"~/s\")); s.listen(); c,_=s.accept(); f=socket.recv_fds(c,1,1); time.sleep(90)" >/dev/null 2>&1 & sleep 1.5
        me bash -c "box run two python3 -c \"import socket,os; s=socket.socket(socket.AF_UNIX); s.connect(os.path.expanduser(\\\"~/s\\\")); socket.send_fds(s,[b\\\"x\\\"],[1])\" >~/held"; [ $? = 1 ]'
    ab stop two >/dev/null
    ok "errors can go to a file" bash -c 'me bash -c "box run two ls /nope 2>~/err"; [ $? = 2 ] && grep nope /home/tester/err'
    ok "both in one file stay in order" bash -c 'me bash -c "box run two sh -c \"echo 1; echo 2 >&2; echo 3\" >~/both 2>&1" && [ "$(xargs </home/tester/both)" = "1 2 3" ]'
    ok "output can be added to a file" bash -c 'me bash -c "box run two echo 4 >>~/both" && [ "$(xargs </home/tester/both)" = "1 2 3 4" ]'
    ok "a command that ignores its input file ends" timeout 20 bash -c 'me bash -c "box run two true <~/out"'
    ok "errors stay separate" bash -c '[ -z "$(ab run two sh -c "echo e >&2" 2>/dev/null)" ]'
    ok "a missing program is explained" bash -c 'ab run two nosuchthing 2>&1 | grep "cannot run nosuchthing"'
    ok "exit code 127 for it" bash -c 'ab run two nosuchthing 2>/dev/null; [ $? = 127 ]'
    no "no command, no run" ab run two
    ok "git works" bash -c "cd $Q && ab run two git init -q . && ab run two git status"
    ok "npm works" bash -c "cd $Q/sub && ab run two npm init -y"
    ok "a program installed in the box's home is found" bash -c 'ab run two sh -c "mkdir -p ~/.local/bin; cp /usr/bin/true ~/.local/bin/mine" && ab run two mine'
    ok "terminal programs get a terminal" bash -c 'python3 -c "import pty; pty.spawn([\"runuser\", \"-u\", \"tester\", \"--\", \"box\", \"run\", \"two\", \"tty\"])" | grep /dev/'
    ok "programs end quietly when nobody reads on" bash -c '[ -z "$(ab run two sh -c "yes | head -1 >/dev/null" 2>&1)" ]'
    ok "Ctrl-C ends the command" python3 /src/tests/terminal.py ctrl-c
    ok "a terminal has job control, Ctrl-C there ends only the command" python3 /src/tests/terminal.py shell
    ok "closing the window ends the command" python3 /src/tests/terminal.py close
    (cd $Q || exit; timeout -s INT 3 runuser -u tester -- box run two sleep 779 </dev/null | cat)
    no "an interrupted command in a pipe ends too" pgrep -f 'sleep 77[9]'
    ok "ending box at any moment ends the command, quickly" python3 /src/tests/terminal.py early
    ok "shell opens a terminal" bash -c 'echo "echo in-\$AGENTSANDBOX" | ab shell two | grep in-two'

    echo "== background jobs"
    ab port two add 8124 >/dev/null
    job=$(cd $Q/sub && ab run two --background python3 -u -m http.server 8124 --bind 127.0.0.1 | grep -oP 'job \K[0-9a-f]{6}')
    export job
    ok "a job keeps running, its port is reachable" until_ok curl -sSf -m 3 http://127.0.0.1:8124/
    ok "jobs lists it" bash -c 'ab jobs two | grep "$job  python3 -u -m http.server 8124"'
    ok "list counts it" bash -c 'ab list | grep "1 running, see"'
    ok "output shows what it printed" until_ok bash -c 'ab output two $job | grep "GET / HTTP"'
    ok "output drops terminal tricks" bash -c 'j=$(ab run -b two printf "\033]0;evil\007\033[31mred\033[0m\010\n" | grep -oP "job \K\w+"); until_ok bash -c "ab output two $j | grep red"; ab output two $j | grep -v systemd | grep -qx red'
    ok "a job has the same sandbox" bash -c 'p=$(systemctl show -P MainPID agentsandbox-job-two-$job); grep -q "Seccomp:.2" /proc/$p/status &&
        grep -q "CapBnd:.0000000000000000" /proc/$p/status && [ $(stat -c %U /proc/$p) = agentsandbox-two ] && ! test -e /proc/$p/root/home/tester/private'
    no "a made-up job is refused" ab stop two '../../x'
    ok "stop ends one job" ab stop two "$job"
    no "it is gone" curl -sS -m 3 http://127.0.0.1:8124/
    ab run two --background sleep 778 >/dev/null; ab revoke two $Q >/dev/null
    no "revoke ends jobs" pgrep -f 'sleep 77[8]'
    ab grant two $Q >/dev/null
    ab port two add 8125 >/dev/null
    python3 -m http.server 8125 --bind 127.0.0.1 >/dev/null 2>&1 & srv=$!; sleep .5
    ok "a port in use here does not block commands" ab run two true
    ok "but there is a warning" bash -c 'ab run two true 2>&1 | grep "8125 is already in use"'
    kill $srv; ab port two remove 8125 >/dev/null

    no "output of a made-up job is an error" ab output two ffffff
    ab run -b two sleep 776 >/dev/null
    ok "changing to read only says what it ended" bash -c 'ab grant two --ro /home/tester/other | grep "ended: 1"'
    ab grant two $Q >/dev/null

    echo "== start"
    ok "keeps any command running" bash -c "cd $Q/sub && ab start two python3 -u -m http.server 8124 --bind 127.0.0.1"
    me touch $Q/sub/marker
    ok "in the folder where it was started" until_ok bash -c 'curl -sSf -m 3 http://127.0.0.1:8124/ | grep marker'
    ok "output without a job shows it" bash -c 'ab output two | grep "GET / HTTP"'
    ok "list shows it" bash -c 'ab list | grep "start    python3 -u -m http.server 8124"'
    ab stop two >/dev/null; no "stop ends it and closes its port" bash -c 'ss -Hltn | grep :8124'
    ok "start without a command runs the last one" bash -c 'ab start two && until_ok curl -sSf -m 3 http://127.0.0.1:8124/'
    ab port two add 8126 >/dev/null
    ok "start with another command replaces it" ab start two python3 -m http.server 8126 --bind 127.0.0.1
    ok "the new one answers" until_ok curl -sSf -m 3 http://127.0.0.1:8126/
    no "the old one is gone" curl -sSf -m 3 http://127.0.0.1:8124/
    ab stop two >/dev/null
    python3 -m http.server 8126 --bind 127.0.0.1 >/dev/null 2>&1 & srv=$!; sleep .5
    no "start fails if a port is taken" ab start two
    kill $srv
    ab start two nosuchthing >/dev/null; sleep 4
    ok "a missing program is not retried forever" bash -c '[ "$(systemctl show -P NRestarts agentsandbox@two)" = 0 ]'

    echo "== at the same moment"
    me bash -c 'for i in $(seq 12); do mkdir -p ~/many/$i; echo S >~/many/$i/f; done'
    for i in $(seq 12); do ab grant two /home/tester/many/$i >/dev/null; done
    bad=0
    for i in 12 11 10 9 8 7; do
        ab stop two >/dev/null; systemctl stop agentsandbox-prep@two
        ab run two true & sleep 0.$((i * 4 % 10)); ab revoke two /home/tester/many/$i >/dev/null || bad=1; wait $!
        ! in_ two "cat /home/tester/many/$i/f" 2>/dev/null || bad=1
    done
    ok "revoke while the box starts" test $bad = 0
    in_ two 'mkdir ~/big; cd ~/big; for i in $(seq 300); do mkdir $i; (cd $i; seq 200 | xargs touch); done'
    (while sleep .05; do ab run two true || break; done) >/dev/null 2>&1 & loop=$!
    ok "remove while commands are started" ab remove two --yes
    wait $loop
    ok "projects are intact" bash -c 'grep S /home/tester/many/1/f && test -e /home/tester/other/sub/marker'
    ok "nothing left behind" bash -c '! ls -d /var/lib/agentsandbox/two /etc/agentsandbox/two.json /etc/systemd/system/*[@-]two[-.]* 2>/dev/null'
}

ssh_() {
    echo "== ssh"
    D=/home/other/k; export D
    runuser -u other -- bash -c 'mkdir -p ~/k; for k in a b; do ssh-keygen -q -t ed25519 -N "" -C "key $k" -f ~/k/$k; done'
    # From a user who is nobody in particular, as if from another computer. KEY COMMAND...
    con() { local k=$1; shift; runuser -u other -- timeout 20 ssh -n -p 2201 -i $D/$k -o IdentitiesOnly=yes -o BatchMode=yes -o LogLevel=ERROR \
        -o StrictHostKeyChecking=accept-new -o UserKnownHostsFile=$D/known "${O[@]}" agent@"$(hostname -I | cut -d" " -f1)" "$@"; }
    export -f con
    ok "off at first" bash -c 'ab ssh demo | grep "cannot be reached" && ! ss -Hltn | grep :2201'
    no "refuses a private key" bash -c 'ab ssh demo add "$(cat $D/a)"'
    no "refuses nonsense" ab ssh demo add hello
    no "refuses a second line" bash -c 'ab ssh demo add "$(cat $D/a.pub)"$'"'\\n'"'"$(cat $D/b.pub)"'
    no "refuses options before the key" bash -c 'ab ssh demo add "command=\"x\" $(cat $D/a.pub)"'
    ok "a key can be added" bash -c 'ab ssh demo add "$(cat $D/a.pub)" | tee /tmp/added | grep "ssh -a -x -p 2201 agent@"'
    ok "the box need not be running" bash -c '[ -z "$(systemctl list-units --no-legend "agentsandbox-ssh-demo@*")" ] && [ "$(con a whoami)" = agent ]'
    ok "the fingerprint is the right one" bash -c 'grep "$(ssh-keygen -lf $D/known | head -1 | cut -d" " -f2)" /tmp/added'
    no "another key is refused" con b true
    ok "no login with a password" bash -c 'O=(-o PubkeyAuthentication=no); con a true 2>&1 | grep "Permission denied (publickey)"'
    ok "sees granted folders" con a "grep hi $P/a"
    no "and no others" con a "ls /home/tester/private || ls /home/tester/.ssh || ls /etc/agentsandbox"
    ok "has the same sandbox" con a 'grep -q "Seccomp:.2" /proc/self/status && grep -q "CapBnd:.0000000000000000" /proc/self/status && grep -q "NoNewPrivs:.1" /proc/self/status && ! sudo -n true'
    ok "and the same settings" con a '[ "$AGENTSANDBOX" = demo ] && [[ $PATH = /home/agent/.local/bin:* ]] && [ "$HOME" = /home/agent ]'
    ok "blocked websites stay blocked" con a "! curl -sS -m 5 https://example.com/"
    ok "allowed ones work" con a "[ \$(curl -sS -m 12 -o /dev/null -w '%{http_code}' https://api.anthropic.com/) != 000 ]"
    ok "a terminal works" bash -c 'runuser -u other -- script -qec "timeout 10 ssh -tt -p 2201 -i $D/a -o UserKnownHostsFile=$D/known agent@$(hostname -I | cut -d" " -f1) tty" /dev/null </dev/null | grep /dev/pts'
    ok "a login shows the box's prompt" con a 'bash -lic "echo \$PS1" 2>/dev/null | grep "box demo"'
    ok "files can be copied in" bash -c 'H=$(hostname -I | cut -d" " -f1); runuser -u other -- bash -c "echo copied >~/f; scp -q -P 2201 -i $D/a -o UserKnownHostsFile=$D/known ~/f agent@$H:$1/scp"; [ "$(stat -c %U $1/scp)" = tester ]' _ $P
    con a 'sleep 60' & sleep 1
    no "connections cannot touch each other" con a 'pkill -x sleep'
    ok "a program that kills the SSH server hurts only itself" bash -c 'con a "pkill -9 sshd" ; con a true'
    no "the box cannot listen in its place" bash -c 'ss -Hltn -N agentsandbox-demo | grep :2201'
    ok "sshd never has the network connection itself" con a '[ -z "$SSH_CONNECTION" ] || [[ $SSH_CONNECTION = UNKNOWN* ]]'
    no "the box cannot change who may connect" con a 'echo x >>/etc/agentsandbox-ssh/keys || echo x >/etc/agentsandbox-ssh/new || rm -f /etc/agentsandbox-ssh/keys'
    ab run demo python3 -m http.server 8127 --bind 127.0.0.1 --directory $P >/dev/null 2>&1 &
    (O=(-N -L 8200:127.0.0.1:8127); timeout 15 bash -c 'O=(-N -L 8200:127.0.0.1:8127); con a') >/dev/null 2>&1 &
    ok "ports of the box can be reached through it" until_ok curl -sSf -m 2 http://127.0.0.1:8200/a
    ok "a box cannot open ports on the laptop" bash -c 'O=(-o ExitOnForwardFailure=yes -R 8201:127.0.0.1:22); con a true 2>&1 | grep "remote port forwarding failed"'
    ok "the keys of the laptop are not passed on" runuser -u other -- ssh-agent bash -c 'ssh-add -q ~/k/a; ssh-add -l && ssh -n -A -p 2201 -i ~/k/a -o UserKnownHostsFile=~/k/known agent@$1 "[ -z \"\$SSH_AUTH_SOCK\" ] && echo none" | grep none' _ "$(hostname -I | cut -d' ' -f1)"
    no "the other box cannot connect" in_ two 'timeout 5 bash -c ": </dev/tcp/'"$(hostname -I | cut -d' ' -f1)"'/2201"'
    ok "a second box gets its own port" bash -c 'ab ssh two add "$(cat $D/b.pub)" | grep "ssh -a -x -p 2202"'
    no "the key of one box does not open the other" bash -c 'O=(-p 2202); runuser -u other -- ssh -n -p 2202 -i $D/a -o IdentitiesOnly=yes -o BatchMode=yes -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null agent@127.0.0.1 true'
    no "its port cannot be opened twice" ab port two add 2201
    con a 'sleep 61' & sleep 1
    ok "list shows it" bash -c 'ab list | grep "ssh      port 2201, keys: 1, in use"'
    con a 'sleep 600' & sleep 1
    ok "stop ends connections" bash -c 'ab stop demo && ! pgrep -f "sleep 60[0]"'
    ok "the next one starts it again" con a true
    ok "an open port works during a connection" bash -c 'ab port demo add 8128 >/dev/null; (timeout 8 bash -c "con a \"python3 -m http.server 8128 --bind 127.0.0.1\"" >/dev/null 2>&1 &); until_ok curl -sSf -m 2 http://127.0.0.1:8128/'
    con a "cd $P && sleep 601" & sleep 1
    ok "revoke ends connections" bash -c 'ab revoke demo $1 | grep "SSH connections were ended" && ! pgrep -f "sleep 60[1]"' _ $P
    no "and the folder is gone" con a "ls $P/a"
    ok "but SSH works again" con a true
    ok "a second key can be added" bash -c 'ab ssh demo add "$(cat $D/b.pub)" && con b true'
    con a 'sleep 602' & sleep 1
    ok "remove by name ends connections" bash -c 'ab ssh demo remove key a && ! pgrep -f "sleep 60[2]"'
    no "that key no longer works" con a true
    ok "the other one does" con b true
    ok "an update keeps it working" bash -c '/src/install.sh && until_ok con b true'
    no "removing an unknown key is an error" ab ssh demo remove nosuchkey
    ok "the last key closes the port" bash -c 'ab ssh demo remove 1 | grep "port 2201 is closed" && ! ss -Hltn | grep :2201 && ! ls /etc/systemd/system/*demo*ssh* /etc/systemd/system/*ssh-demo* 2>/dev/null'
    no "new-key needs a name" ab ssh demo new-key
    no "new-key refuses strange names" ab ssh demo new-key 'a;b'
    ok "new-key into a file" bash -c 'ab ssh demo new-key my-mac >$D/setup 2>$D/say && grep "sh FILE" $D/say && head -1 $D/setup | grep -x "("'
    runuser -u other -- bash -c 'mkdir -p ~/.ssh; printf "Host x\n  User y\n" >~/.ssh/config'; chmod 644 $D/setup
    ok "running it sets up the laptop" bash -c 'runuser -u other -- env HOME=/home/other bash $D/setup && runuser -u other -- env HOME=/home/other bash $D/setup'
    ok "then ssh needs no options and asks nothing" runuser -u other -- env HOME=/home/other ssh -n -o BatchMode=yes box-demo whoami
    ok "the settings that were there stay" bash -c '[ "$(grep -c Include /home/other/.ssh/config)" = 1 ] && grep -A1 "Host x" /home/other/.ssh/config | grep "User y"'
    ok "the key is private there" bash -c '[ "$(stat -c %a /home/other/.ssh/box-demo.key)" = 600 ]'
    no "and not kept here" grep -rlsF "$(sed -n '/BEGIN/{n;n;p}' $D/setup)" /run /tmp /etc/agentsandbox /var/lib/agentsandbox
    no "the same name cannot be used twice" ab ssh demo new-key my-mac
    ok "on a terminal it explains what to do" bash -c 'runuser -u tester -- script -qec "box ssh demo new-key my-tv" /dev/null </dev/null | tee $D/tty | grep "Copy everything between" && grep my-tv $D/tty'
    ok "a key of another box with this name is not overwritten" bash -c 'H=/home/other/.ssh; echo "box-demo ssh-ed25519 OTHER" >$H/box-demo.known; a=$(md5sum $H/box-demo.key)
        runuser -u other -- env HOME=/home/other sh $D/setup | grep "Nothing was changed" && [ "$a" = "$(md5sum $H/box-demo.key)" ]'
    ok "what it shows can be given to sh, and pasted into zsh and bash" bash -c 'tr -d "\r" <$D/tty | sed -n "/^($/,/^)$/p" >$D/paste; chmod 644 $D/paste
        for sh in sh bash zsh; do runuser -u other -- rm -rf /home/other/.ssh; runuser -u other -- env HOME=/home/other $sh $([ $sh = sh ] || echo -i) <$D/paste 2>&1 | grep "Connect with" && runuser -u other -- env HOME=/home/other ssh -n -o BatchMode=yes box-demo true || exit 1; done'
    ab ssh demo remove my-mac >/dev/null; ok "the last key closes the port again" bash -c 'ab ssh demo remove my-tv && ! ss -Hltn | grep :2201'
    python3 -m http.server 2201 >/dev/null 2>&1 & srv=$!; sleep .5
    no "a port in use is refused" bash -c 'ab ssh demo add "$(cat $D/a.pub)"'
    ok "with the right message" bash -c 'ab ssh demo add "$(cat $D/a.pub)" 2>&1 | grep "2201 is already in use"'
    ok "and leaves nothing behind" bash -c 'ab ssh demo | grep "cannot be reached" && ! ls /etc/systemd/system/*ssh-demo* /etc/systemd/system/*demo-ssh* 2>/dev/null'
    kill $srv
    ab ssh demo add "$(cat $D/a.pub)" >/dev/null; rm /etc/systemd/system/*ssh-demo* /etc/systemd/system/*demo-ssh*; systemctl daemon-reload
    ok "missing units do not keep a box from stopping" ab stop demo
    ok "or the key from being removed" ab ssh demo remove 1
    ab ssh demo add "$(cat $D/a.pub)" >/dev/null; ab ssh demo add "$(cat $D/b.pub)" >/dev/null
    bad=0
    for i in 1 2 3; do  # Somebody connects while the box starts and the key is removed.
        ab stop demo >/dev/null; systemctl stop agentsandbox-prep@demo
        con a 'sleep 603' >/dev/null 2>&1 & sleep 0.$((i * 15)); ab ssh demo remove "key a" >/dev/null; sleep .5
        ! pgrep -f "sleep 60[3]" >/dev/null || bad=1; con a true >/dev/null 2>&1 && bad=1
        ab ssh demo add "$(cat $D/a.pub)" >/dev/null
    done
    ok "a removed key does not slip in while the box starts" test $bad = 0
    ok "a box with SSH can be removed" bash -c 'ab remove two --yes && ! ls /etc/systemd/system/*[@-]two[-.]* 2>/dev/null && ! ss -Hltn | grep :2202'
}

# Before a restart of the container, and after it.
before_reboot() { me bash -c 'mkdir -p ~/.config/prog; echo one >~/.config/prog/conf'; ab link demo /home/tester/.config/prog; ab start demo >/dev/null
    runuser -u other -- ssh-keygen -q -t ed25519 -N '' -f /home/other/r; ab ssh demo add "$(cat /home/other/r.pub)" >/dev/null; }
after_reboot() {
    echo "== after a reboot"
    ok "the box started by itself" until_ok curl -sSf -m 3 http://127.0.0.1:4101/
    ok "folders are back" in_ demo "grep hi $P/a"
    no "read-only is still read-only" in_ demo "echo x >/home/tester/ro/x"
    ok "linked settings are back" in_ demo 'grep one ~/.config/prog/conf'
    ok "check passes" ab check demo
    ok "SSH is back" until_ok runuser -u other -- ssh -n -p 2201 -i /home/other/r -o BatchMode=yes -o StrictHostKeyChecking=accept-new agent@127.0.0.1 true
    ok "no failed services" bash -c '[ -z "$(systemctl --failed --no-legend "agentsandbox*")" ]'
}

if [ $# = 0 ]; then set -- files net life cmds link ssh; fi
[ "$1" = after_reboot ] || setup
for s; do [ $s != ssh ] || s=ssh_; $s; done
echo; echo "$pass passed, $fail failed"; exit $((fail > 0))
