# Sourced by desktop.sh, in-session.sh and in-debian.sh (needs STATE and LINUX_USER).
#
# Debian starts --isolated, so it sees none of the phone's storage. ~/.dockstation/shared-folders
# names the folders it may see, one per line (no spaces in paths; # starts a comment):
#
#   <folder in phone storage>   <where it appears in Linux>
#   Documents/Obsidian          ~/Documents/Vaults
#
# Only those folders appear, read and write; the rest of the phone's storage stays hidden.
# Termux needs storage access ("All files access") for this. Folders that don't exist are skipped.
#
#   mapfile -t shares < <(shared_folders)   then   proot-distro login ... "${shares[@]}" debian
shared_folders() {
  local src dst
  [ -f "$STATE/shared-folders" ] || return 0
  while read -r src dst _; do
    [[ -z $src || $src == \#* || -z $dst ]] && continue
    [[ $src == /* ]] || src="/storage/emulated/0/$src"
    [[ $dst == "~/"* ]] && dst="/home/$LINUX_USER/${dst#\~/}"
    if [ -d "$src" ]; then printf -- '--bind\n%s:%s\n' "$src" "$dst"; fi
  done < "$STATE/shared-folders"
}
