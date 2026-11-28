# >>> dockstation >>>
# Start the Dockstation helper (monitor detection, sshd) whenever a Termux shell starts.
# The Dockstation app opens Termux once after boot so this runs without the user.
[ -x "$HOME/dockstation/dockstationd.sh" ] && "$HOME/dockstation/dockstationd.sh" ensure
# <<< dockstation <<<
