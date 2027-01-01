# Alive for Mac 0.4.2

2027-01-01

- 複数の大きなLiveセットを同時にスキャンするときに、展開したXMLが占めるメモリを抑えました。個々のセットの読み込み上限は変わりません。
- 同じXMLタグが何度も現れるときのコピーと判定を減らし、文字コードの検証を高速化しました。

macOS 14以降（Apple Silicon / Intel） · DMG または ZIP のどちらかをダウンロードしてください。

---

- Reduced peak memory use when scanning several large Live sets at once. The per-set decompression limit remains unchanged.
- Reduced repeated XML tag copying and classification, and sped up UTF-8 validation.

macOS 14+ (Apple Silicon / Intel) · Download either the DMG or ZIP.

MIT. Both license texts and `NOTICE.md` are included in the app and DMG. This is an unofficial port of Alive by RueBlose. It is unaffiliated with the original author or Ableton.
