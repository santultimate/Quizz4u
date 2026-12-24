# flutter_tts modifié pour Quizz4U

Base : flutter_tts 4.2.3 (licence MIT, voir LICENSE). Seul le code Android change,
dans `FlutterTtsPlugin.kt`. La version 4.2.5 a encore ces défauts.

- Les appels au moteur vocal passent par un thread dédié. Sur le thread principal,
  un moteur lent provoquait l'ANR `FlutterTtsPlugin.speak` / `playSilence`.
- Le moteur est créé au premier usage, plus au démarrage de l'application.
- `setSilence` répond enfin : `await setSilence(...)` ne se terminait jamais.
- Un moteur absent ou en échec renvoie une erreur au lieu de réessayer sans fin.
- `example/`, `test/` et `gen/` ont été retirés.
