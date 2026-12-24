# HixOS terminal setup for Fish. Runs only for interactive shells.
status is-interactive; or return

# ---------- PATH: Claude Code and cargo-installed tools ----------
# Not fish_add_path: it skips folders that do not exist yet, so a program would
# not be found in the terminal that has just installed it
for dir in $HOME/.cargo/bin $HOME/.local/bin
    contains -- $dir $PATH; or set --global --export --prepend PATH $dir
end

# ---------- Tokyo Night colors ----------
set -g fish_color_normal c0caf5
set -g fish_color_command 7dcfff
set -g fish_color_keyword bb9af7
set -g fish_color_quote e0af68
set -g fish_color_redirection c0caf5
set -g fish_color_end ff9e64
set -g fish_color_option bb9af7
set -g fish_color_error f7768e
set -g fish_color_param 9d7cd8
set -g fish_color_comment 565f89
set -g fish_color_selection --background=283457
set -g fish_color_search_match --background=283457
set -g fish_color_operator 9ece6a
set -g fish_color_escape bb9af7
set -g fish_color_autosuggestion 6b75a3
set -g fish_pager_color_progress 565f89
set -g fish_pager_color_prefix 7dcfff
set -g fish_pager_color_completion c0caf5
set -g fish_pager_color_description 565f89
set -g fish_pager_color_selected_background --background=283457

# ---------- Greeting ----------
function fish_greeting
    command -q fastfetch; and fastfetch
end

# ---------- Prompt, history search, folder jumps ----------
command -q starship; and starship init fish | source
# Ctrl+R searches history, Ctrl+T finds files
command -q fzf; and fzf --fish | source
command -q zoxide; and zoxide init fish | source

# ---------- Short commands ----------
if command -q eza
    function ll --wraps eza
        eza -la --icons --git $argv
    end
    function lt --wraps eza
        eza --tree --level=2 --icons $argv
    end
end
if command -q bat
    function cat --wraps bat
        bat --paging=never $argv
    end
end
function myip
    curl -s https://ifconfig.me/ip
    echo
end
function reload
    exec fish
end
abbr --add g git
abbr --add ... cd ../..

# cyber: Cybercenter with live data (cyber --demo works offline)
if command -q cybercenter
    function cyber --wraps cybercenter
        cybercenter --config $HOME/.config/cybercenter/config.toml $argv
    end
end

# ---------- Claude Code on the right: Ctrl+Alt+C in Ghostty ----------
# Ghostty turns the key into Ctrl+Alt+Shift+F12 and opens a split (see config.ghostty).
# The current shell leaves its folder in a marker file, the new one picks it up and runs Claude.
if test "$TERM_PROGRAM" = ghostty; and set -q XDG_RUNTIME_DIR
    set -g __claude_side $XDG_RUNTIME_DIR/ghostty-claude-side

    function __claude_side_mark
        printf %s "$PWD" >$__claude_side
    end
    bind ctrl-alt-shift-f12 __claude_side_mark

    # Keep this block last: it waits until Claude exits
    if test -f $__claude_side
        set -l age (path mtime --relative $__claude_side)
        set -l dir (command cat $__claude_side | string collect)
        rm -f $__claude_side
        if test "$age" -lt 10; and test -d "$dir"; and command -q claude
            cd "$dir"
            claude
        end
    end
end
