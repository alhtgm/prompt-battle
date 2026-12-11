# 変更履歴

## 2026-12-10

- 修正（試走場 `view/arena3d/sandbox_3d.gd`）：G を1回押すとステージが2〜3個先まで飛ぶ不具合を直した。
  G でシーンを読み直すと、キーの押し状態（`_keys_down`）が空に戻り、押したままの G を新しいシーンが「今押された」と見なして読み直しを繰り返していた。
  `_keys_down` を `static` にして読み直し後も残すようにした。テスト `test_sandbox_held_key_not_repressed_after_reload`（`tests/test_battle3d.gd`）を追加
- `.gitignore` に追記：Godot が各自のPCで作り直すファイル（`*.import`、`*.uid`、`assets/models/` の中で glb から取り出されたテクスチャ `*.png` `*.jpg`）を Git に入れないようにした。
