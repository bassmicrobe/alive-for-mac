# Alive for Mac 0.4.1

2027-01-01

- 大きなライブラリで、サンプルとプラグインの集計、セットの絞り込み、統計表示にかかるCPU時間を短縮しました。圧縮されたセットの読み込みと波形表示のメモリ使用量も抑えました。
- サンプル一覧で、表示上限を超える候補からも使用頻度や未使用容量の上位を選べるようにしました。表示を素早く切り替えた際に古い集計結果が残る問題も修正しました。
- 書き出し中に同名のファイルやフォルダが作られても、先に保存された内容を保護します。デバイスなどのフォルダ内にシンボリックリンクが含まれる場合はコピーを中止し、該当項目を報告します。
- 診断ログの保存先の確認を強化し、更新確認で開くリンクをこのリポジトリのリリースページに限定しました。

[性能測定と監査結果](AUDIT_2027-01-01.md) · macOS 14以降（Apple Silicon / Intel） · DMG または ZIP のどちらかをダウンロードしてください。

---

- Reduced CPU time for sample and plug-in indexing, filters and statistics in large libraries. Reduced memory use for compressed set processing and waveform previews.
- Ranked sample views now select the top matches across the full result set. Switching views quickly no longer leaves stale results.
- Exports protect files and folders created by another operation at the same destination. Bundles containing nested symbolic links are skipped and reported.
- Added checks for diagnostic log destinations and restricted update links to this repository’s releases.

[Performance and audit report in Japanese](AUDIT_2027-01-01.md) · macOS 14+ (Apple Silicon / Intel) · Download either the DMG or ZIP.

MIT. Both license texts and `NOTICE.md` are included in the app and DMG. This is an unofficial port of Alive by RueBlose. It is unaffiliated with the original author or Ableton.
