# Live wallpaper supervisionado

Implementacao piloto para Hyprland com um unico `mpvpaper ALL`, supervisao por
`systemd --user`, poster estatico compartilhado por Hyprpaper/Hyprlock/Pywal/SDDM,
estado atomico e fallback para Hyprpaper.

## Componentes

- `wallpaperctl.py`: controlador e health checks.
- `systemd/wallpaper-live.service`: renderer live em foreground, com restart limitado.
- `systemd/wallpaper-static.service`: Hyprpaper supervisionado.
- `systemd/wallpaper-fallback.service`: restaura o poster se o renderer falhar.
- `wallpaper-derive.service`: unidade transitoria criada sob demanda por
  `systemd-run --user --nice=15` para gerar o derivado 1080p fora do caminho
  critico da aplicacao.
- `scripts/build-mpvpaper-1.9.sh`: build local do tarball oficial 1.9 com SHA-256 fixado.
- `tests/test_wallpaperctl.py`: testes de configuracao, manifesto e cache de poster.

O piloto nao substitui `/usr/bin/mpvpaper`: o binario 1.9 fica em
`vendor/mpvpaper-1.9/bin/mpvpaper`.

## Preparacao

```bash
./scripts/build-mpvpaper-1.9.sh
./scripts/install-user.sh
./wallpaperctl.py doctor ./odette-grace-of-the-white-swan.3840x2160.mp4
python3 -m unittest -v tests/test_wallpaperctl.py
```

## Uso

```bash
./wallpaperctl.py prepare ./odette-grace-of-the-white-swan.3840x2160.mp4
./wallpaperctl.py live ./odette-grace-of-the-white-swan.3840x2160.mp4
./wallpaperctl.py status
./wallpaperctl.py benchmark --seconds 30 --label live-1080p30
./wallpaperctl.py static /home/gengo/wallpapers/170.jpg
```

O modo `live` usa um derivado H.264 1080p/30 e um poster JPEG. Use `--original`
apenas para comparar o 4K original. A ativacao so e persistida se o servico
estiver ativo, existir uma unica PID de layer `mpvpaper` atendendo aos monitores
e `hwdec-current` confirmar decode por hardware.

### Derivacao assincrona

Com `derive_async: true` (padrao), um wallpaper ainda sem derivado em cache e
aplicado imediatamente a partir do arquivo original, em poucos segundos. O
encode 1080p roda depois em `wallpaper-derive.service` e, ao terminar, a fonte e
trocada no `mpvpaper` em execucao via IPC (`loadfile`), sem reiniciar o servico e
sem piscar a tela. Se o IPC falhar, o controlador reaplica pelo caminho normal,
ja com o cache quente.

A troca so acontece se a selecao ainda for a mesma: se outro wallpaper for
escolhido no meio do encode, a unidade anterior e parada e o derivado antigo fica
apenas cacheado. Enquanto o derivado nao existe, o estado registra
`derived: false` e `derive_pending`; `restore`/`restart` usam
`original_requested` para nao confundir isso com um pedido explicito de `--original`.

Com `derive_async: false` o comportamento volta a ser bloqueante: a aplicacao so
retorna depois do encode terminar. `prepare` continua sincrono e serve para
aquecer o cache antes do uso.

### Preparacao sem saturar o desktop

A derivacao usa duas threads no decoder e no encoder, uma thread de filtros e
limite de CPU de 200% na unidade de segundo plano (equivalente a dois CPUs
logicos, cerca de 17% da capacidade dos 12 CPUs deste notebook). Nice 15,
CPUWeight 10 e IOWeight 10 deixam o trabalho com prioridade baixa. O limite se
aplica ao preparador; o renderer continua usando VAAPI normalmente.

O filtro seleciona os mesmos frames pelo FPS antes de aplicar Lanczos, evitando
redimensionar quadros que seriam descartados. Resolucao/FPS ja configurados,
libx264 medium, CRF 20 e yuv420p foram preservados. Os caches existentes continuam
validos e os originais permanecem intactos. Esses derivados continuam sendo a
baseline 1920w/30fps, sem promessa de equivalencia sem perdas ao original 4K.

Um video novo pode levar mais tempo para terminar o cache, com menor disputa por
CPU e memoria durante o uso do computador. `derive_threads`, `derive_cpu_quota`
e `derive_timeout` (1800 s) permitem ajustar esse equilibrio em
`config/wallpaperctl.json`. O caminho sincrono `prepare` tambem limita threads;
a cota do systemd vale para a unidade assincrona. O limite ampliado de tempo evita
abortar prematuramente o encode ao reduzir o paralelismo.

## Estado e logs

```text
~/.local/state/wallpaperctl/current.json
~/.local/state/wallpaperctl/benchmarks.jsonl
~/.local/share/wallpaperctl/videos/
~/.local/share/wallpaperctl/posters/
$XDG_RUNTIME_DIR/wallpaperctl/live.json
$XDG_RUNTIME_DIR/wallpaperctl/mpv.sock
```

```bash
journalctl --user -u wallpaper-live.service -u wallpaper-fallback.service -b
journalctl --user -u wallpaper-derive.service -b
systemctl --user status wallpaper-live.service wallpaper-static.service
```

## Rollback

```bash
./wallpaperctl.py static /home/gengo/wallpapers/170.jpg
systemctl --user disable --now wallpaper-live.service wallpaper-static.service
systemctl --user disable wallpaper-fallback.service
```

Os arquivos de configuracao nao sao apagados; o controlador altera somente os
campos `path =` de Hyprpaper e o primeiro `path =` do Hyprlock, por escrita atomica.
