# calabash
this is a simple Bash script collection to make some Debian (and a little Ubuntu) administration task more easy :)

## disclaimer
this document is still a work in progress, please be patient and check the comments in the scripts for more info

## installation
just clone or download the repository and merge the `usr` folder from the repository with the `usr` folder on your Linux box

### installation from github

You can manually launch these commands to install the Calabash script collection:

    apt-get update && apt-get upgrade
    apt-get install wget unzip
    wget https://github.com/istricesrl/calabash/archive/refs/heads/master.zip
    unzip -qq ./master.zip
    cp -R ./calabash-master/usr/. /usr/
    rm -rf ./master.zip
    rm -rf ./calabash-master

Or if you want you can just download the install.sh script and let it do all the work for you:

    wget https://raw.githubusercontent.com/istricesrl/calabash/master/install.sh && chmod +x ./install.sh && ./install.sh

after doing so, Calabash will be available on your system without needing to take any further steps.

## config files
calabash uses a few config file to keep important informations at hand, these are usually located in /etc and
here are a short description for each one

### /etc/mysql.conf
if you install the MySQL/MariaDb server fron the `va.lamp.setup.sh` script, this file will be created with the
connection data needed for other `va.mysql.*` scripts to run; the file format is the one needed for use with the
`--defaults-file` parameter of most MySQL tools

## script
as a general rule, the scripts of this collection, if launched without parameters, do nothing but simply print their
own syntax, therefore they can always be launched without parameters safely

when this is not true, it is because the script simply generates such output (for example `va.txt.timestamp.compressed.sh`)
or when the script launches an interactive interface, so that the user can possibly stop the procedure if
he does not want to go on (for example `va.lamp.setup.sh`)

### bak script
these scripts are intended to simplify copy, archive and backup operations

#### va.bak.sh
this script creates a backup copy of a file or a directory

usage:

    va.bak.sh FILE|DIRECTORY [PATH] [REASON]

example:

    va.bak.sh /etc/mysql/my.cnf /var/backups/ pre-tuning

will create `/var/backups/20200703112437-pre-tuning/etc/mysql/my.cnf` if launched on 2020/07/03 11:24:37, preserving
permissions, ownership and timestamps, and will print the destination path on stdout so that the caller can capture it

the timestamp (created via `va.txt.timestamp.compressed.sh`) names the **containing directory**, while the copy keeps the
original file name and, most importantly, its real extension; the second parameter is the base destination and defaults
to `/var/backups`, the third one is an optional reason appended to the timestamp

**why the copy is not left next to the original with the timestamp appended to its name**, as this script used to do: a
great many mechanisms on a Linux box decide what to do with a file by looking at its **final** extension, and a trailing
timestamp hides it. Real cases found on one of our servers: a copy of a maintenance script in `/etc/cron.daily/` was not
executed by run-parts only because its name contained dots; a copy of a script in `/etc/profile.d/` was not sourced by
every shell only because the glob is `*.sh`; a copy of a ModSecurity rules file was not loaded only because the include
is `rules/*.conf`, and duplicate rule IDs would have stopped Apache from starting; and inside an Apache document root the
`FilesMatch` denying `.bak .conf .key .pem .sql` is anchored at the end of the name, so `page.php.bak.20200703112437`
does not match it and gets served in clear text, which means public source code

use `va.disk.file.backup.check.sh` to find copies that do not follow this convention

for the historical behaviour (copy next to the original, timestamp appended to the name) export `VA_BAK_LEGACY=1` before
calling; it is a transitional compatibility switch, do not use it in new scripts

#### va.bak.tar.sh
this script creates a compressed archive from a file or a directory

usage:

    va.bak.tar.sh SOURCE [DEST] [z|j] [quiet]

example:

    va.bak.tar.sh /etc /var/backups/ z quiet

this creates a tar archive compressed with gzip in `/var/backups/etc.20200703112437.tar.gz` if launched on 2020/07/03 11:24:37,
without any output on stdout (quiet mode)

### disk script
these scripts are intended to inspect and tidy up what is stored on disk

#### va.disk.file.backup.check.sh
this script lists the files that look like backup copies left around in the given paths, that is copies whose name hides
the real extension behind a suffix (`sshd_config.20200703112437`, `my.cnf.bak`, `site.conf.old.2`); see `va.bak.sh`
above for why those are a problem and not just untidy

usage:

    va.disk.file.backup.check.sh /PATH [/PATH ...]

it exits 1 when it finds something and 0 when it does not, so it can be used from monit or from a cron script:

    #!/bin/bash
    va.disk.file.backup.check.sh /etc

backups created by system tools (`*.dpkg-old`, `*.ucf-dist`, `passwd-`, `shadow-`, ...) and files shipped by packages
with a legitimate tail (`*.conf.example`, `*.yaml.skeleton`, `exim4.conf.template`, `my.cnf.fallback`) are not reported

### vpn script
these scripts check that a VPN is really protecting the traffic; like the other checks they need no arguments, and
when no tunnel is up they just say so and exit 0, so they are harmless when run from `va.sys.check.all.sh`

#### va.vpn.check.sh
this script runs the five checks of a full tunnel VPN: the tunnel interface exists (`tun*`, `wg*`, `tap*`), the route
to the internet goes through it, every nameserver in `/etc/resolv.conf` is reached through it (DNS leak), no IPv6
traffic leaves outside of it, and the public IP the world sees (address, country, provider, from ifconfig.co)

usage:

    va.vpn.check.sh [ripristina]

when run as root it also comments out temporarily the nameservers outside the tunnel, prefixing them with
`#va.vpn.check# ` (a copy of the file goes to `/var/backups/resolv.conf.va.vpn.check`); `ripristina` removes the
prefix, and anyway the VPN client or the network manager rewrite the file on the next connection

example:

    sudo va.vpn.check.sh
    sudo va.vpn.check.sh ripristina

it exits with the number of failed checks, so 0 means everything is fine

#### va.vpn.riseup.canary.check.sh
this script checks the warrant canary of Riseup (https://riseup.net/canary): it verifies the PGP signature with the
Riseup key, pinned by fingerprint and fetched once from keys.openpgp.org into a dedicated keyring
(`~/.cache/va.vpn.riseup.canary`), and checks that it has been renewed for the last deadline (the first of February,
May, August and November); TOLLERANZA is the number of days of delay accepted after the deadline (default 14)

usage:

    va.vpn.riseup.canary.check.sh [TOLLERANZA]

example:

    va.vpn.riseup.canary.check.sh 7

it exits 0 when the canary is fine, 1 when it is late, 2 when the signature is missing or not valid

### tor script
these scripts route all the traffic of a machine through Tor (transparent proxy) and check that nothing leaks; they are
meant for a Debian based workstation or virtual machine, not for a server: while the proxy is on, the LAN is not
reachable and incoming connections, SSH included, are cut. they only cover the traffic of the machine itself, not the
one forwarded for containers or other hosts

#### va.tor.setup.sh
this script installs Tor and the tools needed by the other scripts, writes the transparent proxy ports (TransPort 9040,
DNSPort 5353) in a marked block of `/etc/tor/torrc`, verifies the configuration and restarts the daemon; it does not
touch the firewall. a copy of the file goes to `/var/backups/torrc.va.tor`; if the ports are already set by hand
it stops without changing anything

usage:

    va.tor.setup.sh [ripristina]

`ripristina` removes the block from `torrc`, the packages stay installed

example:

    sudo va.tor.setup.sh

#### va.tor.start.sh
this script starts Tor, waits for it to be connected, turns IPv6 off and loads the firewall rules: only the Tor daemon
can go out, DNS and TCP are redirected to Tor, everything else is logged with the prefix `FUORI-TOR: ` and rejected.
the rules live in their own `VA_TOR` chains, so the existing ones are not touched; they are lost at reboot. if any step
fails everything is rolled back

usage:

    va.tor.start.sh [forza]

when there are incoming SSH sessions the script refuses to start, because they would be cut; `forza` starts it anyway

example:

    sudo va.tor.start.sh

#### va.tor.stop.sh
this script removes the `VA_TOR` chains, puts IPv6 back as it was and stops Tor, but only if it was started by
`va.tor.start.sh`; from that moment programs go out with the real IP address again, even the ones left open

usage:

    va.tor.stop.sh

example:

    sudo va.tor.stop.sh

#### va.tor.test.sh
this script runs eight checks: the daemon, the exit through the SOCKS proxy, IPv4 without proxy, IPv6, DNS, UDP, open
connections of programs other than Tor, and the firewall rules; without root it cannot see the firewall and the
processes of the other users

usage:

    va.tor.test.sh

example:

    sudo va.tor.test.sh

it exits with the number of failed checks, so 0 means everything goes through Tor

### riseup script
these scripts turn the Riseup VPN on and off and check that nothing leaks and that Riseup can still be trusted; they
are meant for a Debian based workstation with a graphical session, not for a server. the client packaged in Debian and
Kali (0.25.8) carries a certificate authority that expired in 2024 and can't connect by itself: these scripts give it
the current one

#### va.riseup.setup.sh
this script installs `riseup-vpn` and the tools needed by the other scripts, then downloads the Riseup certificate
authority to `/usr/local/share/va.riseup/ca.crt`, only if its SHA256 fingerprint is the one written in the script. on
the Ubuntu releases that don't have the package it adds the `ppa:leapcodes/riseup-vpn` repository

usage:

    va.riseup.setup.sh [ripristina]

`ripristina` removes the certificate and the PPA, if the script added it; the packages stay installed

example:

    sudo va.riseup.setup.sh

#### va.riseup.start.sh
this script launches the client, keeps the current certificate in place as long as the client runs and waits up to 120
seconds for the tunnel; the power button in the client window must be pressed by hand. run it as your own user, not as
root. it refuses to start when another VPN or the `va.tor.start.sh` firewall is on

usage:

    va.riseup.start.sh [forza]

when there are SSH sessions the script refuses to start, because they could be cut; `forza` starts it anyway

example:

    va.riseup.start.sh

#### va.riseup.stop.sh
this script closes the client, the tunnel and the client firewall, and checks that they are really gone; run it as the
same user of the start. from that moment programs go out with the real IP address again, even the ones left open

usage:

    va.riseup.stop.sh

example:

    va.riseup.stop.sh

it exits with the number of things still on

#### va.riseup.test.sh
this script checks the client and the tunnel, runs `va.vpn.check.sh` (full tunnel, DNS, IPv6, public IP address), checks
that the client kill switch is on and tries to go out from the network card, bypassing the tunnel; then it checks the
Riseup warrant canary with `va.vpn.riseup.canary.check.sh`, even when the VPN is off

usage:

    va.riseup.test.sh

example:

    va.riseup.test.sh

as root, `va.vpn.check.sh` also comments out the nameservers outside the tunnel. it exits with the number of failed
checks, 0 when everything is fine

### wget script
these are script designed to make it easier to use wget in common tasks

#### va.wget.pages.list.sh
this script creates a simple list of all URLs from a web site; it is useful if you want a map of the site or so

usage:

    va.wget.pages.list.sh URL FILE

example:

    va.wget.pages.list.sh https://some.site.tld /tmp/urlsofsomesite.txt

### takeout script
these scripts save a whole machine before switching it off, either to move it elsewhere or just to archive it; they run
on the machine that receives the takeout and reach the old one through ssh with a key, so nothing is written on the
old machine but `/root/takeout/`

#### va.takeout.inventory.sh
this script takes the census of the machine: services, sites, databases, cron, DNS names, executables not coming from
any package, cloud provider; it writes the package list, the firewall rules and a system sheet into `/root/takeout/` on
the remote machine, and the inventory plus the list of expected archives into `/var/backups/NAME/YYYYMMDD-takeout/`

    va.takeout.inventory.sh 203.0.113.10 oldweb

#### va.takeout.site.inventory.sh
this script takes the census of a single site, either a CloudPanel site (`/home/USER/`, found by user or domain) or a
classic one (`/var/www/SITE/`): site files, vhosts, PHP-FPM pool, certificates, logrotate, crontab, databases and their
MySQL users; it writes the site sheet into `/root/takeout/sito.SITE/` on the remote machine and the inventory plus the
list of expected archives into `/var/backups/SITE/YYYYMMDD-takeout/`, then pull and verify work as for a whole machine;
CloudPanel backup copies (`/home/USER/backups`) are left out and can be added to pull as an extra path

    va.takeout.site.inventory.sh 203.0.113.10 www.example.com

#### va.takeout.pull.sh
this script streams through ssh one archive per item of the inventory (`etc.tar.gz`, `root.tar.gz`, `home.USER.tar.gz`,
`var.www.SITE.tar.gz`, `var.lib.mysql.DB.sql.gz`, `var.lib.mysql.users.USER.sql.gz`, ...) and resumes where it stopped
if launched again; extra paths can be added as arguments

    va.takeout.pull.sh 203.0.113.10 /var/backups/oldweb/20261022-takeout /var/backups/oldsite

#### va.takeout.verify.sh
this script checks that every expected archive is there, can be read through and is complete, and that `SHA256SUMS`
matches; it exits with 1 if anything is wrong

    va.takeout.verify.sh /var/backups/oldweb/20261022-takeout

## Acknowledgments
This project was made possible by the contributions of many people. Since it would be impossible to list them all and I would risk forgetting someone,
I want to thank everyone who, with their work, made this project possible. Thank you all!!!
