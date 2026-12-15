function my_opam_init() {
  setopt local_options
  setopt extendedglob

  local opambin
  if ! opambin=$(command -v opam) {
    return
  }

  local opamenv="$ZSH/cache/opam-env"
  if [[ "$opambin" -nt "$opamenv" ]] {
    rm -f "$opamenv"
  }

  # Cache `opam env` output.
  if [[ -z "$opamenv"(#qN.mh-6) ]] {
    "$opambin" env --shell=zsh | grep -v '^PATH=' > "$opamenv"
    zcompile "$opamenv"
  }

  source "$opamenv"
  path=("$OPAM_SWITCH_PREFIX/bin" $path)
}

function my_opam_completion() {
  local opam_complete_src="$HOME/.opam/opam-init/complete.zsh"
  local opam_complete_link="$ZSH/bash-completions/opam"
  if [[ -f "$opam_complete_src" ]] {
    if [[ ! -L "$opam_complete_link" || "$(readlink "$opam_complete_link")" != "$opam_complete_src" ]] {
      ln -sf "$opam_complete_src" "$opam_complete_link"
    }
  } elif [[ -L "$opam_complete_link" ]] {
    rm "$opam_complete_link"
  }
}

my_opam_init
my_opam_completion
