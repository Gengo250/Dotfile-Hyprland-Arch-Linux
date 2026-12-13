#!/usr/bin/env bash
set -euo pipefail

die() { printf 'dotfiles-update: %s\n' "$*" >&2; exit 1; }

usage() {
    cat <<'USAGE'
Uso: dotfiles-update [--check | --validate] [--target DIRETORIO]
  sem opcao   Busca origin/main, atualiza por fast-forward e reaplica os links.
  --check     Consulta novas versoes sem alterar os arquivos ou links instalados.
  --validate  Confere o clone e o remoto localmente, sem acessar a rede.
  --target    Destino dos links (padrao: diretorio pessoal do usuario).
  --help      Mostra esta ajuda.
Edicoes conflitantes interrompem a atualizacao; nenhum backup/stash e criado.
USAGE
}

write_applied() {
    printf '%s\n' "$1" > "$applied_file.tmp"
    mv -- "$applied_file.tmp" "$applied_file"
}

remove_retired_links() {
    local rel candidate source_path
    while IFS= read -r -d '' rel; do
        # Only remove links owned by this checkout whose source was deleted.
        # Real files and links to other checkouts remain untouched.
        while [[ "$rel" != '.' ]]; do
            candidate="$target_dir/$rel"
            source_path="$repo_dir/$rel"
            if [[ -L "$candidate" && ! -e "$source_path" ]] &&
                [[ "$(readlink -m -- "$candidate")" == "$source_path" ]]; then
                unlink -- "$candidate"
            fi
            rel="$(dirname -- "$rel")"
        done
    done < <(git -C "$repo_dir" diff --no-renames --name-only --diff-filter=D -z \
        "$applied_commit" HEAD --)
}

# Parse the complete function before Git can replace this script during update.
main() {
    local mode=update script_path git_dir origin_url branch upstream_commit ahead behind
    local applied_commit applied_file repo_dir target_dir="$HOME"
    local -a stow_args
    while (( $# )); do
        case "$1" in
            --check|--validate)
                [[ "$mode" == update ]] || die 'Escolha apenas --check ou --validate.'
                mode="${1#--}" ;;
            --target)
                (( $# >= 2 )) && [[ -n "$2" && "$2" != --* ]] || die '--target exige um diretorio.'
                target_dir="$2"; shift ;;
            --help|-h) usage; return 0 ;;
            *) die "Opcao desconhecida: $1" ;;
        esac
        shift
    done
    for tool in git readlink; do
        command -v "$tool" >/dev/null || die "Dependencia ausente: $tool"
    done
    script_path="$(readlink -f -- "${BASH_SOURCE[0]}")"
    repo_dir="$(dirname -- "$script_path")"
    [[ "$(git -C "$repo_dir" rev-parse --show-toplevel 2>/dev/null)" == "$repo_dir" ]] ||
        die 'Use um clone Git completo do repositorio, nao um download ZIP.'
    origin_url="$(git -C "$repo_dir" config --get remote.origin.url)" || die 'Remoto origin ausente.'
    case "$origin_url" in
        https://github.com/Gengo250/Dotfile-Hyprland-Arch-Linux|\
        https://github.com/Gengo250/Dotfile-Hyprland-Arch-Linux.git|\
        git@github.com:Gengo250/Dotfile-Hyprland-Arch-Linux|\
        git@github.com:Gengo250/Dotfile-Hyprland-Arch-Linux.git) ;;
        *) die 'origin deve apontar para Gengo250/Dotfile-Hyprland-Arch-Linux. Nenhum remoto foi alterado.' ;;
    esac
    branch="$(git -C "$repo_dir" symbolic-ref --quiet --short HEAD)" || die 'HEAD destacado; volte para main.'
    [[ "$branch" == main ]] || die 'Execute a atualizacao na branch main.'
    [[ "$(git -C "$repo_dir" config --get branch.main.remote)" == origin &&
       "$(git -C "$repo_dir" config --get branch.main.merge)" == refs/heads/main ]] ||
        die 'Configure main para acompanhar origin/main antes de atualizar.'
    if [[ "$mode" == validate ]]; then
        printf 'Clone valido: main acompanha o origin do seu dotfile.\n'
        return 0
    fi
    command -v flock >/dev/null || die 'Dependencia ausente: flock (util-linux).'
    git_dir="$(git -C "$repo_dir" rev-parse --absolute-git-dir)"
    exec 9>"$git_dir/dotfiles-update.lock"
    flock -n 9 || die 'Outra atualizacao esta em andamento.'
    for state in MERGE_HEAD CHERRY_PICK_HEAD REVERT_HEAD rebase-merge rebase-apply; do
        [[ ! -e "$git_dir/$state" ]] || die 'Conclua a operacao Git em andamento antes de atualizar.'
    done
    if [[ "$mode" == update ]]; then
        command -v stow >/dev/null || die 'Instale GNU Stow antes de atualizar.'
        [[ -d "$target_dir" ]] || die 'O diretorio de destino nao existe.'
        target_dir="$(readlink -f -- "$target_dir")"
        case "$target_dir/" in "$repo_dir/"*) die 'O destino dos links deve ficar fora do clone.' ;; esac
        git -C "$repo_dir" diff --cached --quiet || die 'Ha alteracoes preparadas no indice. Conclua seu trabalho antes de atualizar.'
    fi
    printf 'Consultando origin/main...\n'
    git -C "$repo_dir" fetch --no-tags origin refs/heads/main:refs/remotes/origin/main ||
        die 'Nao foi possivel consultar o remoto. Verifique conexao e autenticacao.'
    upstream_commit="$(git -C "$repo_dir" rev-parse refs/remotes/origin/main)"
    read -r ahead behind < <(git -C "$repo_dir" rev-list --left-right --count "HEAD...$upstream_commit")
    printf 'Disponiveis: %s commit(s). Commits locais exclusivos: %s.\n' "$behind" "$ahead"
    [[ "$mode" != check ]] || return 0
    [[ "$ahead" == 0 ]] || die 'Historico local possui commits exclusivos. Integre suas personalizacoes manualmente; nenhuma mesclagem foi feita.'

    applied_file="$git_dir/dotfiles-applied"
    applied_commit="$(git -C "$repo_dir" rev-parse HEAD)"
    if [[ -f "$applied_file" ]]; then
        IFS= read -r applied_commit < "$applied_file"
        [[ "$applied_commit" =~ ^[0-9a-f]{40,64}$ ]] &&
            git -C "$repo_dir" cat-file -e "$applied_commit^{commit}" ||
            die 'Registro da ultima aplicacao invalido; revise .git/dotfiles-applied.'
    else
        write_applied "$applied_commit"
    fi
    git -C "$repo_dir" -c merge.autoStash=false merge --ff-only --no-autostash \
        --no-overwrite-ignore "$upstream_commit" ||
        die 'Alteracoes locais impedem a atualizacao. Revise git status e git diff; nenhum backup, stash ou reset foi executado.'

    stow_args=(--dir "$(dirname -- "$repo_dir")" --target "$target_dir" \
        --no-folding --restow "$(basename -- "$repo_dir")")
    if ! stow --simulate "${stow_args[@]}"; then
        die 'Os arquivos Git foram atualizados, mas ha conflitos nos links. Preserve/mova os arquivos conflitantes e execute dotfiles-update novamente.'
    fi
    remove_retired_links
    stow "${stow_args[@]}" || die 'Falha ao reaplicar links. Corrija o conflito e execute novamente.'
    write_applied "$(git -C "$repo_dir" rev-parse HEAD)"
    printf 'Dotfiles atualizados e links aplicados em %s.\n' "$target_dir"
    printf 'Recarregue Hyprland/Eww ou reabra os aplicativos para aplicar a nova configuracao.\n'
}

main "$@"
