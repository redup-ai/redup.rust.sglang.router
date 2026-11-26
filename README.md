# redup.rust.sglang-router

Rust-роутер для SGLang-воркеров: принимает OpenAI/`/generate` запросы и
разносит их по воркерам (load-aware, cache-aware, session affinity, P/D
disaggregation). Начинен в standalone-репозиторий с вендоренными
`vendor/sglang-api-types` и `vendor/sglang-processor`.

## Происхождение кода

Это **форк** [`sgl-router`](https://github.com/sgl-project/sglang) основной
ветки `sgl-project/sglang` (каталог `sgl-router/`). Оригинал — Apache-2.0.
Всё, что не перечислено ниже как доработка, — неизменный upstream-код.

**Что доработано в этом форке:**

1. **Zstd-сжатие тела запроса на хопе router → worker** (флаг
   `--compress-worker-bodies`, порог `--compression-min-bytes`). По умолчанию
   **выключено**. См. секцию «Сжатие» ниже.
2. **Автономная сборка**: path-зависимости `sglang-api-types` и
   `sglang-processor` перенесены в `vendor/`; убран импорт `rust/` workspace
   исходного репозитория.
3. **Минималистичная поставка**: убраны PyPI-упаковка (`pyproject.toml`),
   crate-бенчмарки (`benches/`), Grafana-дашборд (`monitoring/`),
   `EXAMPLES.md`/`BENCHMARKS.md`, справочные `ARCHITECTURE.md`/`REFERENCE.md`
   и скрипт `scripts/build.sh`.

Лицензия на новые/изменные части — MIT (см. `LICENSE`); происхождение —
`NOTICE`.

## Сборка и запуск

```bash
cargo build --release
./target/release/sgl-router \
  --host 0.0.0.0 --port 30000 \
  --model-id deepseek-ai/DeepSeek-V4-Flash-Vision-Exp \
  --worker-urls http://worker:80
```

Или через Docker:

```bash
docker build -t redup.rust.sglang-router:dev .
docker run --rm -p 30000:30000 redup.rust.sglang-router:dev \
  --host 0.0.0.0 --port 30000 \
  --model-id deepseek-ai/DeepSeek-V4-Flash-Vision-Exp \
  --worker-urls http://worker:80
```

`--model-id` обязателен. `sgl-router --help` выводит все флаги.

## Сжатие запросов router → worker

Форк умеет zstd-сжимать JSON-тело, которое уходит воркеру, сокращая байты на
большом хопе router→worker. **По умолчанию выключено**; включение:

```bash
sgl-router \
  --host 0.0.0.0 --port 30000 \
  --model-id deepseek-ai/DeepSeek-V4-Flash-Vision-Exp \
  --worker-urls http://worker:80 \
  --compress-worker-bodies --compression-min-bytes 1024
```

- `--compress-worker-bodies` — включить zstd-сжатие тел запросов к воркеру.
- `--compression-min-bytes N` — сжимать только тела от `N` байт (по умолчанию
  `1024`), чтобы маленькие промпты не получали оверхед.

При включении роутер шлёт тело с заголовком `x-body-compressed: zstd`. Воркер
обязан его распаковать — значит воркер должен работать с
**`SGLANG_ENABLE_REQUEST_DECOMPRESSION=true`** (активирует SGLang-овый
`RequestDecompressionMiddleware`). Воркер поддерживает **только zstd**
декомпрессию запросов; gzip — нет. Если воркер не может распаковать тело
(env не задан), запрос падает с `json_invalid`.

> `x-body-compressed` не входит в whitelist форвардинга заголовков роутера,
> поэтому клиентский заголовок сжатия воркеру не пробрасывается. Заголовок
> добавляет только сам роутер, и только при включённом
> `--compress-worker-bodies`.

## Конфигурация

Роутер конфигурируется только CLI-флагами (нет файла конфига). Все флаги и их
поведение описаны в `sgl-router --help`.

## Лицензия

Новые/изменённые части этого репозитория — MIT (см. `LICENSE`). Поднятый
upstream-код `sgl-router` — Apache-2.0; происхождение указано в `NOTICE`.
