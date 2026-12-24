#!/usr/bin/env zsh
# A Home Assistant OS for tests, in QEMU on a Linux computer with an Intel or an AMD processor.
#
#   machine.zsh start           fetches it, starts it, and waits until it takes a command
#   machine.zsh run <command>   runs one line in it, as root
#   machine.zsh stop            stops it, and throws it away
#
# It needs qemu-system-x86, qemu-utils, ovmf, dosfstools, mtools and xz-utils. Its network is its own: only this computer
# reaches it, on 127.0.0.1. So it finds no device of a house, and it never takes the name of the Home Assistant there.

setopt err_exit no_unset pipe_fail
readonly here=${0:A:h}
readonly folder=${0:A:h:h:h}/tmp/home-assistant-os
readonly version=18.4 checksum=756ec485b1b153099ca53e88a5eebd63a801d56b791afe5c6d63ef94a35dc02d
readonly port=22222

fail() { print -ru2 -- "machine: $1"; exit 1 }
run() {
  ssh -i $folder/key -p $port -o BatchMode=yes -o ConnectTimeout=5 -o StrictHostKeyChecking=no \
    -o UserKnownHostsFile=/dev/null -o LogLevel=ERROR root@127.0.0.1 "$@"
}
running() { [[ -s $folder/pid ]] && kill -0 $(<$folder/pid) 2>/dev/null }

start() {
  local file=haos_ova-$version.qcow2 second
  running && fail 'it runs already'
  for tool in qemu-system-x86_64 qemu-img mkfs.fat mcopy xz ssh-keygen; do
    whence $tool >/dev/null || fail "it needs $tool"
  done
  mkdir -p $folder
  cd $folder
  if [[ ! -s $file ]]; then
    curl -fsSL -o $file.xz https://github.com/home-assistant/operating-system/releases/download/$version/$file.xz
    print -r -- "$checksum  $file.xz" | sha256sum --check --quiet || fail "$file.xz does not have the checksum"
    xz -d $file.xz
  fi
  # Each start is the first one of a new machine.
  qemu-img create -q -f qcow2 -F qcow2 -b $file disk.qcow2
  rm -f key key.pub config.img
  ssh-keygen -q -t ed25519 -N '' -C orac-test -f key
  # Home Assistant OS takes the key for its root shell from a USB stick with this name.
  mkfs.fat -n CONFIG -C config.img 16384 >/dev/null
  mcopy -i config.img key.pub ::authorized_keys
  qemu-system-x86_64 -machine q35 -accel kvm -cpu host -smp 2 -m 4096 -bios /usr/share/ovmf/OVMF.fd \
    -drive if=virtio,format=qcow2,file=disk.qcow2,cache=unsafe \
    -device qemu-xhci -drive if=none,id=config,format=raw,file=config.img -device usb-storage,drive=config \
    -nic user,model=virtio-net-pci,hostfwd=tcp:127.0.0.1:$port-:22222 \
    -display none -serial file:console -daemonize -pidfile pid
  for second in {1..600}; do
    if run true 2>/dev/null; then print "machine: Home Assistant OS $version takes commands"; return; fi
    running || break
    sleep 1
  done
  tail -n 30 console
  fail 'it does not take a command'
}

stop() {
  if running; then kill $(<$folder/pid); fi
  rm -f $folder/{pid,disk.qcow2,config.img,key,key.pub,console}
}

case ${1:-} in
  start) start ;;
  run) shift; run "$@" ;;
  stop) stop ;;
  *) sed -n '2,9s/^# \{0,1\}//p' $0; exit 1 ;;
esac
