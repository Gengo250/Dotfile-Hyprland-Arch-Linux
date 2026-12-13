# Live wallpapers

Para adicionar um live wallpaper, copie o video para esta pasta. O seletor
aberto por `SUPER + J` reconhece automaticamente arquivos `mp4`, `webm`,
`mkv`, `mov` e `m4v`.

Na primeira abertura depois de copiar ou substituir um video, o seletor valida
o arquivo e gera um poster JPEG em cache. Ao confirmar um card, o controlador
`~/.local/bin/wallpaperctl` prepara somente o video escolhido, aplica o tema e
ativa o renderer supervisionado.

Comandos seguros de verificacao:

```bash
~/scripts/select_live_wallpaper.sh --validate
~/scripts/select_live_wallpaper.sh --prepare-assets
~/scripts/select_live_wallpaper.sh --preview-only
~/.local/bin/wallpaperctl status
```

`--preview-only` permite abrir e confirmar o seletor sem trocar o wallpaper.
