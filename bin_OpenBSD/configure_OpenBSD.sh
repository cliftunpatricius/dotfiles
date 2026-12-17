#!/bin/sh

set -e

#
# Immediate Exit Conditions
#

test "${ME_OPERATING_SYSTEM}" = "OpenBSD" || exit 1

#
# Determine Functionalities
#

is_router="false"
if test -f "${HOME}"/.is_router
then
	is_router="true"
fi
readonly is_router

#
# Configure doas(1) via doas.conf(5)
#

if test -f /etc/doas.conf
then
	doas cmp -s /etc/doas.conf "${HOME}/dotfiles/config_OpenBSD/doas.conf" || {
		printf 'Updating /etc/doas.conf ... '
		doas cp -a "${HOME}/dotfiles/config_OpenBSD/doas.conf" /tmp/doas.conf
		doas chmod 600 /tmp/doas.conf
		doas chown root:wheel /tmp/doas.conf
		doas cp -a /tmp/doas.conf /etc/doas.conf
		printf 'done\n'
	}
else
	printf 'Creating /etc/doas.conf ... '
	printf 'Enter the root user ' >&2
	su -l root -c "cp -a '${HOME}/dotfiles/config_OpenBSD/doas.conf' /tmp/doas.conf;
		chmod 600 /tmp/doas.conf;
		chown root:wheel /tmp/doas.conf;
		cp -a /tmp/doas.conf /etc/doas.conf"
	printf 'done\n'
fi

#
# X Server (via Xenodm)
#
# X server is run (even on "non-GUI" systems) for the following features:
# - Idle timeout suspend + screen lock
# - Lid closed suspend + screen lock
# - Session-wide ssh-add server
#

if doas rcctl ls off | grep -q '^xenodm$'
then
	printf 'Enabling xenodm ... '
	doas rcctl enable xenodm
	printf 'done\n'
	printf 'Log out and back in (or restart) to start xenodm.\n' >&2
fi

#
# Battery
#

test -d /etc/apm || doas mkdir /etc/apm

apm_files="$(find "${HOME}"/dotfiles/config_OpenBSD/apm -type f)"
readonly apm_files

for src in ${apm_files}
do
	dst="/etc/apm/$(basename "${src}")"

	test -f "${dst}" || {
		printf 'Touching %s ... ' "${dst}"
		doas touch "${dst}"
		printf 'done\n'
	}
	cmp -s "${dst}" "${src}" || {
		printf 'Updating %s ... ' "${dst}"
		doas cp -a "${src}" "${dst}"
		doas chown root:wheel "${dst}"
		doas chmod 750 "${dst}"
		printf 'done\n'
	}
done

if doas rcctl ls off | grep -q '^apmd$'
then
	printf 'Enabling apmd in automatic mode ... '
	doas rcctl set apmd status on
	printf 'done\n'
fi

if test "$(rcctl get apmd flags)" != "-A -z 15"
then
	printf 'Configuring apmd to suspend when charge <= %s ... ' "15%"
	doas rcctl set apmd flags -A -z 15
	printf 'done\n'
fi

#
# Audio
#

# Need to look it up again, but I am pretty sure this means (on _my_ system)
# default to the built-in headphone jack, but use the expansion card headphone
# jack if it is plugged in (if not plugged in before boot, have to restart at
# least whatever program is outputing audio and possibly `sndiod` as well.
if test "$(rcctl get sndiod flags)" != "-f rsnd/0 -F rsnd/1"
then
	printf 'Configuring sndiod to "external" audio if available ... '
	doas rcctl set sndiod flags -f rsnd/0 -F rsnd/1
	printf 'done\n'
fi

#
# wsconsctl
#

cmp -s /etc/wsconsctl.conf "${HOME}/dotfiles/config_OpenBSD/wsconsctl.conf" || {
	printf 'Updating /etc/wsconsctl.conf ... '
	doas cp -a "${HOME}/dotfiles/config_OpenBSD/wsconsctl.conf" /etc/wsconsctl.conf
	doas chown root:wheel /etc/wsconsctl.conf
	doas chmod 644 /etc/wsconsctl.conf
	printf 'done\n'
}

#
# sysctl
#

cat "${HOME}/dotfiles/config_OpenBSD/sysctl_common.conf" > /tmp/sysctl

if test "true" = "${is_router}"
then
	cat "${HOME}/dotfiles/config_OpenBSD/sysctl_router.conf" >> /tmp/sysctl
fi

cmp -s /etc/sysctl.conf "/tmp/sysctl.conf" || {
	printf 'Updating /etc/sysctl.conf ... '
	doas cp -a "/tmp/sysctl.conf" /etc/sysctl.conf
	doas chown root:wheel /etc/sysctl.conf
	doas chmod 644 /etc/sysctl.conf
	printf 'done\n'
}

#
# sshd
#

if test -n "$(grep -E '^#PasswordAuthentication[[:blank:]]+.*$' /etc/ssh/sshd_config)" \
	-o -n "$(grep -E '^PasswordAuthentication[[:blank:]]+yes$' /etc/ssh/sshd_config)"
then
	printf 'Disabling sshd PasswordAuthentication ...\n'

	printf 'Writing new config to /tmp/sshd_config ...\n'
	sed -E \
		-e 's/^#PasswordAuthentication[[:blank:]]+.*$/PasswordAuthentication no/' \
		-e 's/^PasswordAuthentication[[:blank:]]+yes$/PasswordAuthentication no/' \
		/etc/ssh/sshd_config |
		tee /tmp/sshd_config >/dev/null

	printf 'Validating /tmp/sshd_config ...\n'
	doas sshd -t -f /tmp/sshd_config || {
		printf 'Failed validation of /tmp/sshd_config'
		exit 1
	}

	printf 'Moving /tmp/sshd_config to /etc/ssh/sshd_config ...\n'
	doas mv /tmp/sshd_config /etc/ssh/sshd_config

	if doas rcctl ls on | grep -q '^sshd$'
	then
		printf 'Restarting sshd ...\n'
		doas rcctl restart sshd
	fi
fi

if doas rcctl ls off | grep -q '^sshd$'
then
	printf 'Enabling sshd ... '
	doas rcctl enable sshd
	printf 'done\n'
fi

#
# Network Interfaces
#

if test "true" = "${is_router}"
then
	test -f "${HOME}"/.wan_intf \
		-a -f "${HOME}"/.lan_intf \
		-a -f "${HOME}"/.lan_intf_inet || {
		printf 'Missing at least one of in %s: %s, %s, %s\n' \
			"${HOME}" \
			.wan_intf \
			.lan_intf \
			.lan_intf_inet \
			>&2
		exit 1
	}

	## WAN

	wan_intf="$(cat "${HOME}"/.wan_intf)"
	readonly wan_intf

	test "inet autoconf" = "$(cat /etc/hostname."${wan_intf}" 2>/dev/null)" || {
		echo "inet autoconf" | doas tee /etc/hostname."${wan_intf}"
		doas sh /etc/netstart
	}

	doas chown root:wheel /etc/hostname."${wan_intf}"
	doas chmod 640 /etc/hostname."${wan_intf}"

	## LAN

	lan_intf="$(cat "${HOME}"/.lan_intf)"
	readonly lan_intf

	cmp -s "${HOME}"/.lan_intf_inet /etc/hostname."${lan_intf}" || {
		cat "${HOME}"/.lan_intf_inet | doas tee /etc/hostname."${lan_intf}"
		doas sh /etc/netstart
	}

	doas chown root:wheel /etc/hostname."${lan_intf}"
	doas chmod 640 /etc/hostname."${lan_intf}"
fi

#
# DHCP
#

if test "true" = "${is_router}"
then
	test -f "${HOME}"/.dhcpd.conf || {
		printf 'Missing %s\n' \
			"${HOME}"/.dhcpd.conf \
			>&2
		exit 1
	}

	dhcpd -nc "${HOME}"/.dhcpd.conf || {
		printf 'dhcpd validation failed on %s\n' \
			"${HOME}"/.dhcpd.conf \
			>&2
	}

	cmp -s "${HOME}"/.dhcpd.conf /etc/dhcpd.conf || {
		cat "${HOME}"/.dhcpd.conf | doas tee /etc/dhcpd.conf
		doas rcctl restart dhcpd
	}

	if doas rcctl ls off | grep -q '^dhcpd$'
	then
		printf 'Enabling dhcpd ... '
		doas rcctl enable dhcpd
		printf 'done\n'
	fi

	test "${lan_intf}" = "$(doas rcctl get dhcpd |
		grep '^dhcpd_flags=.*' |
		awk -F '=' '{print $2;}'
	)" || {
		printf 'Setting dhcpd flags ... '
		doas rcctl set dhcpd flags "${lan_intf}"
		printf 'done\n'
	}
fi

#
# PF
#

if test "true" = "${is_router}"
then
	test -f "${HOME}"/.pf.conf || {
		printf 'Missing %s\n' \
			"${HOME}"/.pf.conf \
			>&2
		exit 1
	}

	pfctl -nf "${HOME}"/.pf.conf || {
		printf 'pf validation failed on %s\n' \
			"${HOME}"/.pf.conf \
			>&2
		exit 1
	}

	cmp -s "${HOME}"/.pf.conf /etc/pf.conf || {
		cat "${HOME}"/.pf.conf | doas tee /etc/pf.conf
		pfctl -f "${HOME}"/.pf.conf
	}
fi

#
# unbound
#

if test "true" = "${is_router}"
then
	test -f "${HOME}"/.unbound.conf || {
		printf 'Missing %s\n' \
			"${HOME}"/.unbound.conf \
			>&2
		exit 1
	}

	unbound-checkconf -q "${HOME}"/.unbound.conf || {
		printf 'unbound validation failed on %s\n' \
			"${HOME}"/.unbound.conf \
			>&2
		exit 1
	}

	cmp -s "${HOME}"/.unbound.conf /var/unbound/etc/unbound.conf || {
		cat "${HOME}"/.unbound.conf | doas tee /var/unbound/etc/unbound.conf
		doas rcctl restart unbound
	}
fi

#
# unwind (??)
#


#
# ddclient
#



#
# Printing (WIP)
#
# Inspiration:
# - https://openbsdhandbook.com/printing/#configuring-printing-with-lpd
# - https://www.paedubucher.ch/articles/basic-printing-on-openbsd/
#

# In case a USB connection is needed at some point
doas chown daemon /dev/ulpt0
doas chmod 600 /dev/ulpt0

cmp -s /etc/printcap "${HOME}/dotfiles/config_OpenBSD/printcap" || {
	printf 'Updating /etc/printcap ... '
	doas cp -a "${HOME}/dotfiles/config_OpenBSD/printcap" /etc/printcap
	doas chown root:wheel /etc/printcap
	doas chmod 644 /etc/printcap
	printf 'done\n'
}
if test ! -d /var/spool/output/brother
then
	doas mkdir -p /var/spool/output/brother
fi
doas chown -R daemon:daemon /var/spool/output/brother
doas chmod 770 /var/spool/output/brother

if doas rcctl ls off | grep -q '^lpd$'
then
	printf 'Enabling lpd ... '
	doas rcctl enable lpd
	printf 'done\n'
fi

if test "true" = "${is_router}"
then
	test -f "${HOME}"/.sshd_port || {
		printf 'Missing a %s file.\n' \
			"${HOME}"/.sshd_port \
			>&2
		exit 1
	}

	sshd_port="$(cat "${HOME}"/.sshd_port)"
	readonly sshd_port

	if test -n "$(grep -E '^#Port[[:blank:]]+.*$' /etc/ssh/sshd_config)" \
		-o -n "$(grep -E '^Port[[:blank:]]+22$' /etc/ssh/sshd_config)"
	then
		printf 'Changing sshd Port to %s ...\n' \
			"${sshd_port}"

		printf 'Writing new config to /tmp/sshd_config ...\n'
		sed -E \
			-e 's/^#Port[[:blank:]]+.*$/Port '"${sshd_port}"'/' \
			-e 's/^Port[[:blank:]]+22$/Port '"${sshd_port}"'/' \
			/etc/ssh/sshd_config |
			tee /tmp/sshd_config >/dev/null

		printf 'Validating /tmp/sshd_config ...\n'
		doas sshd -t -f /tmp/sshd_config || {
			printf 'Failed validation of /tmp/sshd_config'
			exit 1
		}

		printf 'Moving /tmp/sshd_config to /etc/ssh/sshd_config ...\n'
		doas mv /tmp/sshd_config /etc/ssh/sshd_config

		if doas rcctl ls on | grep -q '^sshd$'
		then
			printf 'Restarting sshd ...\n'
			doas rcctl restart sshd
		fi
	fi

	readonly router_pkgs="ddclient iperf3 speedtest-cli"



	printf 'This is a router.\n'
	exit
fi

#
# Packages
#

### Standard Packages

# Add Solene's obsdfreqd ??
readonly packages="bible-kjv
castget
clamav
cmus
curl
enscript
epr-reader
exfat-fuse
flac
ffmpeg
flashrom
frotz
ghostscript--
git
got
lynx
mplayer
newsboat
pdfgrep
pdftk
plass
rsync--
shellcheck
spleen
ssh-copy-id
syncthing
tree
vorbis-tools
wireguard-tools
xclip
yt-dlp"

readonly gui_packages="calibre
firefox
mpv
mupdf--
openbsd-backgrounds
ungoogled-chromium
vimb"

readonly high_performance_packages="abcde
opam"

readonly high_performance_gui_packages="celestia
stellarium"

printf 'Installing/updating packages ...\n'
# shellcheck disable=SC2046
doas pkg_add $(printf '%s' "${packages}" | tr '\n' ' ')

if test "true" = "${ME_GUI}"
then
	printf 'Installing/updating GUI packages ...\n'
	# shellcheck disable=SC2046
	doas pkg_add $(printf '%s' "${gui_packages}" | tr '\n' ' ')
fi

if test "true" = "${ME_HIGH_PERFORMANCE}"
then
	printf 'Installing/updating high performance packages ...\n'
	# shellcheck disable=SC2046
	doas pkg_add $(printf '%s' "${high_performance_packages}" | tr '\n' ' ')
fi

if test "true" = "${ME_HIGH_PERFORMANCE}" -a "true" = "${ME_GUI}"
then
	printf 'Installing/updating high performance GUI packages ...\n'
	# shellcheck disable=SC2046
	doas pkg_add $(
		printf '%s' "${high_performance_gui_packages}" |
		tr '\n' ' '
	)
fi

printf 'Removing unused dependencies ...\n'
doas pkg_delete -a

#
# OCaml Source-based Packages
#

if command -v opam >/dev/null 2>/dev/null \
	&& opam env --switch="${OCAML_COMPILER_VERSION}" >/dev/null 2>/dev/null
then
	readonly opam_packages="cpdf"

	if test -z "$(command -v cpdf 2> /dev/null)"
	then
		printf 'Initializing opam ...\n'
		# Add an "${HOME}"/.opamrc and possibly avoid init?
		opam init
	fi

	# Update present packages
	printf 'Updating opam package list ...\n'
	opam update -q --color=never
	printf 'Upgrading opam packages ...\n'
	opam upgrade -yq --color=never

	printf 'Installing any missing opam packages ...\n'
	# shellcheck disable=SC2046
	opam install -q --color=never \
		$(printf '%s' "${opam_packages}" | tr '\n' ' ')
fi

#
# ClamAV
#

# To-do: configure clamav to auto-update
