# My theme is a fork of Pure https://github.com/sindresorhus/pure
#
# Based on Pure 1.28.5 (d88d365). To backport, read what changed upstream
# since then, `git diff d88d365..HEAD -- pure.zsh` in Pure's repo, and update
# the version here. Pure indents with tabs and this file with 2 spaces, so
# read the diff rather than apply it, or use `git apply --ignore-whitespace`.
# zsh-async is Pure's own copy, async.zsh, loaded by antidote and pinned to a
# commit in zsh/zsh_plugins.txt. When backporting, read its changes too, test
# that the shell survives `kill -9 $(pgrep -P $$)` (which kills the worker),
# and move the pin.
#
# Changed on purpose:
# - Names are prompt_my_* and :prompt:my:*, but the PURE_* variables stay.
# - Git status shows a green dot for staged and a red one for unstaged changes,
#   and the branch is green when clean and yellow when dirty, in place of
#   Pure's `*`. They come from Pure's detailed dirty check (one `git status`),
#   always on and run on every prompt.
# - The prompt marks where it starts and where command output starts (OSC 133),
#   for tmux's copy mode to jump between prompts.
# - It works without zsh-async, just without Git info.
#
# Left out on purpose:
# - Background `git fetch`, and cancelling it when I run `git pull`. It fetches
#   on almost every prompt, changes the repo behind my back, collides with my
#   own pull, and needs workarounds for every way of logging in (SSH, gpg-agent,
#   approval prompts). Upstream fixed it about 20 times. The arrows compare
#   against my last fetch instead.
# - Execution time of the last command. Not needed.
# - The ✦ for suspended jobs (Ctrl+Z). I don't use jobs, so it's simpler without.
# - Python virtualenv, conda and nix-shell names, and the Node.js version. Not
#   needed. Their psvar slots and PROMPT template lines are gone too.
# - Delaying the dirty check for 30 minutes after a slow one (over 5 seconds),
#   with the branch in red while the result is cached. I didn't like that
#   logic, so the dirty check runs on every prompt.
# - Showing user@host inside containers. Only matters for shells run in one.
# - Passing $GIT_DIR and $GIT_WORK_TREE on to the async worker, with the
#   "generation" counters that go with it. I never export them, and it's about
#   200 lines.
# - Dimmed `/` in the path. Cosmetic, and Pure draws it with a subshell on
#   every redraw.
# - The prompt_pure_precustom hook for extra segments, since I can edit this
#   file, and the zstyle switches to hide Git info or stop setting the title,
#   which I never needed. The one to hide the hostname came with Pure's
#   prompt_pure_state_setup.
# - Guards against Oh My Zsh themes, Prezto's RPROMPT and pyenv, since I don't
#   use frameworks, and the system report and preview command, which are for
#   Pure's bug reports and README.

prompt_my_set_title() {
  setopt localoptions noshwordsplit

  # Emacs terminal does not support settings the title.
  (( ${+EMACS} || ${+INSIDE_EMACS} )) && return

  # Only write the escape when standard output is a terminal, or it would corrupt the output of a non-interactive script that sources Pure and redirects its stdout to a file or a pipe.
  # $TTY is not a substitute: zsh also sets it from a tty on stdin, so it stays non-empty for `zsh script.zsh > out` run from a terminal.
  [[ -t 1 ]] || return

  case $TTY in
    # Don't set title over serial console.
    /dev/ttyS[0-9]*) return;;
  esac

  # Show hostname if connected via SSH and host display is enabled.
  local hostname=
  if (( psvar[13] )) && (( ${prompt_my_state[show_host]:-1} )); then
    # Expand in-place in case ignore-escape is used.
    hostname="${(%):-(%m) }"
  fi

  local -a opts
  case $1 in
    expand-prompt) opts=(-P);;
    ignore-escape) opts=(-r);;
  esac

  # Set title atomically in one print statement so that it works when XTRACE is enabled.
  print -n $opts $'\e]0;'${hostname}${2}$'\a'
}

prompt_my_preexec() {
  # Shows the current directory and executed command in the title while a process is active.
  # The root directory has no name, so show `/`.
  prompt_my_set_title 'ignore-escape' "${${PWD:t}:-/}: $2"

  # Mark where the command's output starts (OSC 133 C), for tmux's copy mode.
  print -n $'\e]133;C\e\\'
}

# Change the colors if their value are different from the current ones.
prompt_my_set_colors() {
  local color_temp key value
  # Quote the expansion so an empty color value does not shift the key/value pairs and corrupt the palette.
  for key value in "${(@kv)prompt_my_colors}"; do
    zstyle -t ":prompt:my:$key" color "$value" && continue
    case $? in
      1) # The current style is different from the one from zstyle.
        zstyle -s ":prompt:my:$key" color color_temp
        prompt_my_colors[${key}]=$color_temp ;;
      2) # No style is defined.
        prompt_my_colors[${key}]=${prompt_my_colors_default[${key}]} ;;
    esac
  done

  return 0
}

prompt_my_preprompt_render() {
  setopt localoptions noshwordsplit

  unset prompt_my_async_render_requested

  # The branch is yellow with unstaged (*) or untracked (?) changes, green
  # otherwise, and uncolored until the first dirty check.
  typeset -g prompt_my_git_branch_color=default
  if (( ${+prompt_my_git_dirty} )) {
    if [[ $prompt_my_git_dirty == *[*?]* ]] {
      prompt_my_git_branch_color=$prompt_my_colors[git:dirty]
    } else {
      prompt_my_git_branch_color=$prompt_my_colors[git:clean]
    }
  }

  # Update psvar values. PROMPT uses %(NV.true.false) to conditionally
  # render each part. See prompt_my_setup for the PROMPT template.
  #
  # psvar[13]: Username flag (set once in prompt_my_state_setup).

  # psvar[14]: Git branch name.
  psvar[14]=${prompt_my_vcs_info[branch]}

  # psvar[16]: Git action (rebase/merge).
  psvar[16]=${prompt_my_vcs_info[action]}

  # psvar[17]: Git arrows (push/pull).
  psvar[17]=${prompt_my_git_arrows}

  # psvar[18]: Git stash symbol.
  psvar[18]=
  [[ -n $prompt_my_git_stash ]] && psvar[18]=${PURE_GIT_STASH_SYMBOL-≡}

  # psvar[24]: Staged changes dot, psvar[25]: Unstaged changes dot.
  psvar[24]=
  [[ $prompt_my_git_dirty == *+* ]] && psvar[24]=●
  psvar[25]=
  [[ $prompt_my_git_dirty == *\** ]] && psvar[25]=●

  # Build a fingerprint from all dynamic prompt components to detect changes
  # without expanding PROMPT.
  local -a prompt_fingerprint_parts=(
    "${psvar[13]}"
    "${psvar[14]}"
    "${psvar[16]}"
    "${psvar[17]}"
    "${psvar[18]}"
    "${psvar[24]}"
    "${psvar[25]}"
    "${prompt_my_state[prompt]}"
    "${prompt_my_git_branch_color}"
    "${PWD}"
  )
  local prompt_fingerprint="${(pj:|:)${(@qqq)prompt_fingerprint_parts}}"

  if [[ $1 == precmd ]]; then
    # Initial newline, for spaciousness.
    print
  elif [[ $prompt_my_last_prompt != $prompt_fingerprint ]]; then
    # Redraw the prompt.
    prompt_my_reset_prompt
  fi

  typeset -g prompt_my_last_prompt=$prompt_fingerprint
}

prompt_my_precmd() {
  setopt localoptions noshwordsplit

  # Shows the full path in the title.
  prompt_my_set_title 'expand-prompt' '%~'

  # Modify the colors if some have changed..
  prompt_my_set_colors

  # Perform async Git dirty check.
  prompt_my_async_tasks

  # Make sure VIM prompt is reset.
  prompt_my_reset_prompt_symbol

  # Print the preprompt.
  prompt_my_preprompt_render "precmd"
}

prompt_my_async_vcs_info() {
  setopt localoptions noshwordsplit

  # Configure `vcs_info` inside an async task. This frees up `vcs_info`
  # to be used or configured as the user pleases.
  # The worker is a copy of the shell, so first delete the user's styles in it. Their `vcs_info` formats, hooks, and extra checks would change the messages or run slow Git commands. Pure's own jobs get their settings as arguments.
  zstyle -d
  zstyle ':vcs_info:*' enable git
  zstyle ':vcs_info:*' use-simple true
  # Only export three message variables from `vcs_info`.
  zstyle ':vcs_info:*' max-exports 3
  # Export branch (%b), Git toplevel (%R), action (rebase/cherry-pick) (%a)
  zstyle ':vcs_info:git*' formats '%b' '%R' '%a'
  zstyle ':vcs_info:git*' actionformats '%b' '%R' '%a'

  vcs_info

  local -A info
  info[pwd]=$PWD
  # No `%` escaping needed, the branch is rendered literally through `%14v`.
  info[branch]=$vcs_info_msg_0_
  info[top]=$vcs_info_msg_1_
  info[action]=$vcs_info_msg_2_

  print -r - ${(@kvq)info}
}

# Fastest possible way to check if a Git repo is dirty.
# When detailed mode is enabled, outputs markers: * (unstaged), + (staged), ? (untracked).
prompt_my_async_git_dirty() {
  setopt localoptions noshwordsplit
  local untracked_dirty=$1
  local detailed=${2:-0}
  local untracked_git_mode=$(command git config --get status.showUntrackedFiles)
  # Git also accepts any boolean spelling, where false means `no`.
  if [[ ${(L)untracked_git_mode} == (no|false|off|0) ]]; then
    untracked_git_mode='no'
  else
    untracked_git_mode='normal'
  fi

  # Prevent e.g. `git status` from refreshing the index as a side effect.
  export GIT_OPTIONAL_LOCKS=0

  if (( ! detailed )); then
    if [[ $untracked_dirty = 0 ]]; then
      command git diff --no-ext-diff --quiet --exit-code &&
        command git diff --no-ext-diff --cached --quiet --exit-code
      # Only exit code 1 means changes. Errors, like in a bare repository, are clean, as with `git status` below.
      return $(( $? == 1 ))
    else
      test -z "$(command git status --porcelain -u${untracked_git_mode})"
    fi

    return
  fi

  local u_flag
  if [[ $untracked_dirty = 0 ]]; then
    u_flag='-uno'
  else
    u_flag="-u${untracked_git_mode}"
  fi

  local output
  output=$(command git status --porcelain $u_flag)
  [[ -z $output ]] && return 0

  local has_unstaged=0 has_staged=0 has_untracked=0 line
  for line in "${(f)output}"; do
    # Renamed or copied (R, C) in the second column means an intent-to-add file matched a changed one.
    (( ! has_unstaged )) && [[ ${line[2]} == [MTDRCUA] ]] && has_unstaged=1
    (( ! has_staged )) && [[ ${line[1]} == [MTADRCU] ]] && has_staged=1
    (( ! has_untracked )) && [[ $line == '??'* ]] && has_untracked=1
    (( has_unstaged + has_staged + has_untracked == 3 )) && break
  done

  local markers=""
  (( has_unstaged )) && markers+="*"
  (( has_staged )) && markers+="+"
  (( has_untracked )) && markers+="?"

  print -r - "$markers"
  return 1
}

prompt_my_async_git_arrows() {
  setopt localoptions noshwordsplit
  command git rev-list --left-right --count HEAD...@'{u}'
}

prompt_my_async_git_stash() {
  command git rev-list --walk-reflogs --count refs/stash
}

# Try to lower the priority of the worker so that disk heavy operations
# like `git status` has less impact on the system responsivity.
prompt_my_async_renice() {
  setopt localoptions noshwordsplit

  if command -v renice >/dev/null; then
    command renice +15 -p $$
  fi

  if command -v ionice >/dev/null; then
    command ionice -c 3 -p $$
  fi
}

# Reset the Git info shown in the preprompt.
prompt_my_reset_git_info() {
  unset prompt_my_git_dirty prompt_my_git_arrows prompt_my_git_stash
  typeset -gA prompt_my_vcs_info
  prompt_my_vcs_info[branch]=
  prompt_my_vcs_info[top]=
  prompt_my_vcs_info[action]=
}

prompt_my_clear_git_state() {
  prompt_my_reset_git_info
  prompt_my_vcs_info[pwd]=
}

prompt_my_async_init() {
  typeset -g prompt_my_async_inited
  if ((${prompt_my_async_inited:-0})); then
    return
  fi
  # zsh-async isn't installed.
  (( $prompt_my_async_enabled )) || return 1
  if ! async_start_worker "prompt_my" -u -n 2>/dev/null; then
    # Worker failed to start (e.g. zpty permission denied).
    # Degrade gracefully by skipping async git operations.
    return 1
  fi
  prompt_my_async_inited=1
  async_register_callback "prompt_my" prompt_my_async_callback
  async_worker_eval "prompt_my" prompt_my_async_renice
  # Prevent the Git jobs, like `git diff`, from refreshing the index as a side
  # effect, which takes .git/index.lock and can make my own `git add` fail.
  async_worker_eval "prompt_my" export GIT_OPTIONAL_LOCKS=0
}

prompt_my_async_tasks() {
  setopt localoptions noshwordsplit

  # Initialize the async worker. If it fails (e.g. zpty unavailable),
  # skip all async tasks and show prompt without git info.
  if ! prompt_my_async_init; then
    prompt_my_clear_git_state
    return
  fi

  # Update the current working directory of the async workers.
  # If any call fails (dead worker), bail out. The callback's recovery
  # mechanism handles restarting; continuing here would print errors
  # to stderr because the callback gets unregistered during recovery.
  async_worker_eval "prompt_my" builtin cd -q $PWD || return

  typeset -gA prompt_my_vcs_info

  local -H MATCH MBEGIN MEND
  # Whether $PWD left the working tree. A plain prefix match would count
  # ~/code/foo-bar as inside ~/code/foo.
  if [[ ${prompt_my_vcs_info[pwd]} != / &&
    $PWD != ${prompt_my_vcs_info[pwd]} &&
    $PWD != ${prompt_my_vcs_info[pwd]}/* ]]; then
    # Stop any running async jobs.
    async_flush_jobs "prompt_my"

    # Reset Git preprompt variables, switching working tree.
    prompt_my_reset_git_info
  fi
  unset MATCH MBEGIN MEND

  async_job "prompt_my" prompt_my_async_vcs_info || return

  # Only perform tasks inside a Git working tree.
  [[ -n $prompt_my_vcs_info[top] ]] || return

  prompt_my_async_refresh
}

prompt_my_async_refresh() {
  setopt localoptions noshwordsplit

  async_job "prompt_my" prompt_my_async_git_arrows || return

  # Check if the working tree is dirty. Always in detailed mode, which tells
  # unstaged, staged and untracked changes apart for the dots and the branch
  # color, and on every prompt, without Pure's delay after a slow check.
  async_job "prompt_my" prompt_my_async_git_dirty ${PURE_GIT_UNTRACKED_DIRTY:-1} 1 || return

  # If stash is enabled, tell async worker to count stashes
  if zstyle -t ":prompt:my:git:stash" show; then
    async_job "prompt_my" prompt_my_async_git_stash || return
  else
    unset prompt_my_git_stash
  fi
}

prompt_my_check_git_arrows() {
  setopt localoptions noshwordsplit
  local arrows left=${1:-0} right=${2:-0}

  (( right > 0 )) && arrows+=${PURE_GIT_DOWN_ARROW:-⇣}
  (( left > 0 )) && arrows+=${PURE_GIT_UP_ARROW:-⇡}

  [[ -n $arrows ]] || return
  typeset -g REPLY=$arrows
}

prompt_my_async_callback() {
  setopt localoptions noshwordsplit
  local job=$1 code=$2 output=$3 exec_time=$4 next_pending=$6
  local do_render=0

  if [[ $job != '[async]' ]] &&
    (( ! ${prompt_my_async_inited:-0} )); then
    return
  fi

  case $job in
    \[async])
      # Handle all the errors that could indicate a crashed
      # async worker. See zsh-async documentation for the
      # definition of the exit codes.
      if (( code == 2 )) || (( code == 3 )) || (( code == 130 )); then
        # Our worker died unexpectedly, try to recover immediately.
        # TODO(mafredri): Do we need to handle next_pending
        #                 and defer the restart?
        typeset -g prompt_my_async_inited=0
        async_stop_worker prompt_my
        if prompt_my_async_init; then
          prompt_my_async_tasks  # Restart all tasks.
        else
          prompt_my_clear_git_state
          do_render=1
          next_pending=0
        fi

        # Reset render state due to restart.
        unset prompt_my_async_render_requested
      fi
      ;;
    \[async/eval])
      if (( code )); then
        # Looks like async_worker_eval failed,
        # rerun async tasks just in case.
        prompt_my_async_tasks
      fi
      ;;
    prompt_my_async_vcs_info)
      local -A info
      typeset -gA prompt_my_vcs_info

      # Parse output (z) and unquote as array (Q@).
      info=("${(Q@)${(z)output}}")
      local -H MATCH MBEGIN MEND
      if [[ $info[pwd] != $PWD ]]; then
        # The path has changed since the check started, abort.
        return
      fi
      # Check if Git top-level has changed.
      if [[ $info[top] = $prompt_my_vcs_info[top] ]]; then
        # If the stored pwd is part of $PWD, $PWD is shorter and likelier
        # to be top-level, so we update pwd.
        if [[ $prompt_my_vcs_info[pwd] = ${PWD}* ]]; then
          prompt_my_vcs_info[pwd]=$PWD
        fi
      else
        # Store $PWD to detect if we (maybe) left the Git path.
        prompt_my_vcs_info[pwd]=$PWD
      fi
      unset MATCH MBEGIN MEND

      # The update has a Git top-level set, which means we just entered a new
      # Git directory. Run the async refresh tasks.
      [[ -n $info[top] ]] && [[ -z $prompt_my_vcs_info[top] ]] && prompt_my_async_refresh

      # Always update branch, top-level and stash.
      prompt_my_vcs_info[branch]=$info[branch]
      prompt_my_vcs_info[top]=$info[top]
      prompt_my_vcs_info[action]=$info[action]

      do_render=1
      ;;
    prompt_my_async_git_dirty)
      # Unlike Pure, a clean result is an empty value, not unset, because the
      # branch is green when clean and uncolored until the first check.
      local prev_dirty=${prompt_my_git_dirty-unchecked}
      if (( code == 0 )); then
        typeset -g prompt_my_git_dirty=
      else
        typeset -g prompt_my_git_dirty="${output:-*}"
      fi

      [[ $prev_dirty != $prompt_my_git_dirty ]] && do_render=1
      ;;
    prompt_my_async_git_arrows)
      case $code in
        0)
          local REPLY
          prompt_my_check_git_arrows ${(ps:\t:)output}
          if [[ $prompt_my_git_arrows != $REPLY ]]; then
            typeset -g prompt_my_git_arrows=$REPLY
            do_render=1
          fi
          ;;
        *)
          # Non-zero exit status from `prompt_my_async_git_arrows`,
          # indicating that there is no upstream configured.
          if [[ -n $prompt_my_git_arrows ]]; then
            unset prompt_my_git_arrows
            do_render=1
          fi
          ;;
      esac
      ;;
    prompt_my_async_git_stash)
      local prev_stash=$prompt_my_git_stash
      typeset -g prompt_my_git_stash=$output
      [[ $prev_stash != $prompt_my_git_stash ]] && do_render=1
      ;;
  esac

  if (( next_pending )); then
    (( do_render )) && typeset -g prompt_my_async_render_requested=1
    return
  fi

  [[ ${prompt_my_async_render_requested:-$do_render} = 1 ]] && prompt_my_preprompt_render
  unset prompt_my_async_render_requested
}

prompt_my_reset_prompt() {
  if [[ $CONTEXT == cont ]]; then
    # When the context is "cont", PS2 is active and calling
    # reset-prompt will have no effect on PS1, but it will
    # reset the execution context (%_) of PS2 which we don't
    # want. Unfortunately, we can't save the output of "%_"
    # either because it is only ever rendered as part of the
    # prompt, expanding in-place won't work.
    return
  fi

  zle && zle .reset-prompt
}

# Store the prompt symbol, escaped so a `%` in it renders literally.
prompt_my_reset_prompt_symbol() {
  prompt_my_state[prompt]=${${PURE_PROMPT_SYMBOL:-❯}//\%/%%}
}

prompt_my_update_vim_prompt_widget() {
  setopt localoptions noshwordsplit
  # Any other keymap (like `emacs` or a custom one) uses the regular symbol.
  case $KEYMAP in
    vicmd|visual) typeset PURE_PROMPT_SYMBOL=${PURE_PROMPT_VICMD_SYMBOL:-❮};;
  esac
  prompt_my_reset_prompt_symbol

  prompt_my_reset_prompt
}

prompt_my_reset_vim_prompt_widget() {
  setopt localoptions noshwordsplit
  prompt_my_reset_prompt_symbol

  # We can't perform a prompt reset at this point because it
  # removes the prompt marks inserted by macOS Terminal.
}

prompt_my_state_setup() {
  setopt localoptions noshwordsplit

  # Check SSH_CONNECTION and the current state.
  local ssh_connection=${SSH_CONNECTION:-$PROMPT_PURE_SSH_CONNECTION}
  local username hostname
  if [[ -z $ssh_connection ]] && (( $+commands[who] )); then
    # When changing user on a remote system, the $SSH_CONNECTION
    # environment variable can be lost. Attempt detection via `who`.
    local who_out
    who_out=$(who -m 2>/dev/null)
    if (( $? )); then
      # Who am I not supported, fallback to plain who.
      local -a who_in
      who_in=( ${(f)"$(who 2>/dev/null)"} )
      who_out="${(M)who_in:#*[[:space:]]${TTY#/dev/}[[:space:]]*}"
    fi

    # Simplified, only checks partial pattern. Requires either the `::` compression or at least four groups, so a BusyBox `HH:MM:SS` login time (three groups) is not mistaken for a remote address.
    local reIPv6='([0-9a-fA-F:]*::[0-9a-fA-F:]*|([0-9a-fA-F]+:){3,}[0-9a-fA-F]+)'
    local reIPv4='([0-9]{1,3}\.){3}[0-9]+'   # Simplified, allows invalid ranges.
    # Here we assume two non-consecutive periods represents a
    # hostname. This matches `foo.bar.baz`, but not `foo.bar`.
    local reHostname='([.][^. ]+){2}'

    # Usually the remote address is surrounded by parenthesis, but
    # not on all systems (e.g. busybox).
    local -H MATCH MBEGIN MEND
    if [[ $who_out =~ "\(?($reIPv4|$reIPv6|$reHostname)\)?\$" ]]; then
      ssh_connection=$MATCH

      # Export variable to allow detection propagation inside
      # shells spawned by this one (e.g. tmux does not always
      # inherit the same tty, which breaks detection).
      export PROMPT_PURE_SSH_CONNECTION=$ssh_connection
    fi
    unset MATCH MBEGIN MEND
  fi

  local user_color
  # Show `username@host` if logged in through SSH.
  [[ -n $ssh_connection ]] && user_color=user

  # Show `username@host` if root, with username in default color.
  [[ $UID -eq 0 ]] && user_color=user:root

  # Set psvar[13] flag for username display in PROMPT.
  [[ -n $user_color ]] && psvar[13]=1

  # Check if hostname display is enabled (default: yes).
  local show_host=1
  zstyle -T ":prompt:my:host" show || show_host=0

  typeset -gA prompt_my_state
  prompt_my_state+=(
    user_color "$user_color"
    show_host  "$show_host"
  )
  prompt_my_reset_prompt_symbol
}

prompt_my_setup() {
  # Prevent percentage showing up if output doesn't end with a newline.
  export PROMPT_EOL_MARK=''

  # Use `typeset -g` to set the `promptinit` local when called through it, without creating an undeclared global otherwise.
  typeset -ga prompt_opts=(subst percent)

  # Borrowed from `promptinit`. Sets the prompt options in case Pure was not
  # initialized via `promptinit`.
  setopt noprompt{bang,cr,percent,subst} "prompt${^prompt_opts[@]}"

  if [[ -z $prompt_newline ]]; then
    # This variable needs to be set, usually set by promptinit.
    typeset -g prompt_newline=$'\n%{\r%}'
  fi

  zmodload zsh/datetime
  zmodload zsh/zle
  zmodload zsh/parameter
  zmodload zsh/zutil

  autoload -Uz add-zsh-hook
  autoload -Uz vcs_info
  autoload -Uz async && async 2>/dev/null

  typeset -g prompt_my_async_enabled=$(( $? == 0 ))

  # The `add-zle-hook-widget` function is not guaranteed to be available.
  # It was added in Zsh 5.3.
  autoload -Uz +X add-zle-hook-widget 2>/dev/null

  # Set the colors.
  typeset -gA prompt_my_colors_default prompt_my_colors
  prompt_my_colors_default=(
    git:arrow            cyan
    git:stash            cyan
    git:branch           242
    git:branch:cached    red
    git:action           yellow
    git:dirty            yellow
    git:clean            green
    git:staged           green
    git:unstaged         red
    host                 242
    path                 blue
    prompt:error         red
    prompt:success       cyan
    prompt:continuation  242
    user                 242
    user:root            default
  )
  prompt_my_colors=("${(@kv)prompt_my_colors_default}")

  add-zsh-hook precmd prompt_my_precmd
  add-zsh-hook preexec prompt_my_preexec

  prompt_my_state_setup

  zle -N prompt_my_reset_prompt
  zle -N prompt_my_update_vim_prompt_widget
  zle -N prompt_my_reset_vim_prompt_widget
  if (( $+functions[add-zle-hook-widget] )); then
    add-zle-hook-widget zle-line-finish prompt_my_reset_vim_prompt_widget
    add-zle-hook-widget zle-keymap-select prompt_my_update_vim_prompt_widget
  fi

  # Initialize git globals referenced by PROMPT via prompt subst.
  typeset -gA prompt_my_vcs_info
  typeset -g prompt_my_git_branch_color=default

  # Construct PROMPT once, both preprompt and prompt line. Kept
  # dynamic via variables and psvar, updated each render in
  # prompt_my_preprompt_render. Numbering follows Pure's, which
  # starts at 12 to avoid collisions with low psvar indices which
  # users may rely on (e.g. %v expands psvar[1]). Pure's slots for
  # what I left out stay empty, and mine start at 24.
  #
  #   psvar[13] = username flag, renders user/host (e.g. user@host)
  #   psvar[14] = git branch
  #   psvar[16] = git action (e.g. rebase, merge)
  #   psvar[17] = git arrows (e.g. ⇣⇡)
  #   psvar[18] = git stash symbol (e.g. ≡)
  #   psvar[24] = staged changes dot (●)
  #   psvar[25] = unstaged changes dot (●)
  #
  # Example output:
  #   user@host ~/Code/pure main ● ● rebase ⇣⇡ ≡
  #   ❯
  #
  # Marks where the prompt starts (OSC 133 A), for tmux's copy mode to jump
  # between prompts; terminals that don't know it ignore it. It's part of the
  # prompt because zle clears the line as it draws the prompt, and the mark
  # with it.
  PROMPT=$'%{\e]133;A\e\\%}'
  # Preprompt line: each %(NV..) section only renders when its psvar is non-empty.
  local hostname_part=''
  if (( prompt_my_state[show_host] )); then
    hostname_part='%F{$prompt_my_colors[host]}@%m%f'
  fi
  PROMPT+='%(13V.%F{$prompt_my_colors['"${prompt_my_state[user_color]:-user}"']}%n%f'"${hostname_part}"' .)'
  PROMPT+='%F{${prompt_my_colors[path]}}%~%f'
  PROMPT+='%(14V. %F{${prompt_my_git_branch_color}}%14v%f.)'
  PROMPT+='%(24V. %F{$prompt_my_colors[git:staged]}%24v%f.)'
  PROMPT+='%(25V. %F{$prompt_my_colors[git:unstaged]}%25v%f.)'
  PROMPT+='%(16V. %F{$prompt_my_colors[git:action]}%16v%f.)'
  PROMPT+='%(17V. %F{$prompt_my_colors[git:arrow]}%17v%f.)'
  PROMPT+='%(18V. %F{$prompt_my_colors[git:stash]}%18v%f.)'

  # Newline separating preprompt from prompt.
  PROMPT+='${prompt_newline}'

  # Prompt symbol: turns red if the previous command didn't exit with 0.
  local prompt_indicator='%(?.%F{$prompt_my_colors[prompt:success]}.%F{$prompt_my_colors[prompt:error]})${prompt_my_state[prompt]}%f '
  PROMPT+=$prompt_indicator

  # Indicate continuation prompt by … and use a darker color for it.
  PROMPT2='%F{$prompt_my_colors[prompt:continuation]}… %(1_.%_ .%_)%f'$prompt_indicator

  # Store prompt expansion symbols for in-place expansion via (%). For
  # some reason it does not work without storing them in a variable first.
  typeset -ga prompt_my_debug_depth
  prompt_my_debug_depth=('%e' '%N' '%x')

  # Compare is used to check if %N equals %x. When they differ, the main
  # prompt is used to allow displaying both filename and function. When
  # they match, we use the secondary prompt to avoid displaying duplicate
  # information.
  local -A ps4_parts
  ps4_parts=(
    depth     '%F{yellow}${(l:${(%)prompt_my_debug_depth[1]}::+:)}%f'
    compare   '${${(%)prompt_my_debug_depth[2]}:#${(%)prompt_my_debug_depth[3]}}'
    main      '%F{blue}${${(%)prompt_my_debug_depth[3]}:t}%f%F{242}:%I%f %F{242}@%f%F{blue}%N%f%F{242}:%i%f'
    secondary '%F{blue}%N%f%F{242}:%i'
    prompt     '%F{242}>%f '
  )
  # Combine the parts with conditional logic. First the `:+` operator is
  # used to replace `compare` either with `main` or an ampty string. Then
  # the `:-` operator is used so that if `compare` becomes an empty
  # string, it is replaced with `secondary`.
  local ps4_symbols='${${'${ps4_parts[compare]}':+"'${ps4_parts[main]}'"}:-"'${ps4_parts[secondary]}'"}'

  # Improve the debug prompt (PS4), show depth by repeating the +-sign and
  # add colors to highlight essential parts like file and function name.
  PROMPT4="${ps4_parts[depth]} ${ps4_symbols}${ps4_parts[prompt]}"
}

prompt_my_setup "$@"
