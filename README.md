# Atlas pro iPhone

Ondrův hlasový asistent v iPhonu a CarPlay. Mozek běží na PC (Atlas), appka nahrává hlas,
posílá ho na `http://<pc>:8766/api/hlas` přes Tailscale a přehrává odpověď.

Každý push do `main` sestaví appku na GitHubu a nahraje ji do TestFlightu
(secrets `ASC_KEY_ID`, `ASC_ISSUER_ID`, `ASC_KEY_P8`).
