# 読み取りと保存の契約

## Overview

`Presentation(contentsOf:)`/`data:`は共通モデルと`readWarnings`を返します。
`Presentation.read`は`ReadResult`、`inspect`は本文モデルを構築せずに寸法・枚数・metadata・partsを返します。
画像は`asset(at:)`で必要時に展開してCRCを検査します。外部参照は取得しません。

モデルの寸法はポイント、角度は度。グループ内はローカル座標です。
モデルの値は直接指定した値か、テーマへの参照です。`nil`は継承、`.none`は明示的な「なし」を表します。マスター・レイアウト・テーマは`Presentation.masters`にあり、スライドは`Slide.layoutID`で参照します。継承は自動で適用しません。PPTXの`resolveElement`は限定した継承と、出典・診断を返します。`ColorValue`は色変換の順序を保ち、`ColorResolver`は透明度の変換だけを解決します。

元形式だけにある詳細な値は`nativeDetails(ofElement:onSlide:)`などで、原本のXMLは`sourceXML(ofElement:onSlide:)`で読みます。どちらも呼んだときに原本を読み直し、モデルを変更した後も原本の値を返します。

`write`は保存bytesと警告を返します。bytesは結果の`.data`から取り出します。
PPTX/PPTM/POTX/PPSXの未変更保存は原本bytes。編集保存は変更XMLを再直列化し、未変更パーツの圧縮済payloadを転写します。
文字と表は、変えたrun・段落・セルだけを書き換え、未対応の書式を残します。

編集と一緒に未対応の内容が消えるときは、`WriteOptions.losses`に従います。既定の`.reject`は、損失の全件を持つ`SlideError.lossyWrite`をthrowします。`.report`は保存して警告で返し、`.allow`は指定した機能IDの損失だけを認めます。意味を変えない書き直しは損失に数えません。

PPTMの形式変更、既存のテーマ・マスター・レイアウトの変更、未解釈の要素の移動、まだ保存できない機能の変更、署名付き文書の編集は、`losses`にかかわらず拒否します。

ZIPとXMLの上限は解析量の上限で、プロセスメモリ予算ではありません。
inspectと未変更パーツ転写は全CRC検証ではありません。展開するパーツでCRCを検査します。
Swift 6.4 / Swift 6言語モード。同期codec契約に加え、read / inspect / write / assetのasync overloadを提供します。実処理は`@concurrent`で呼出元Actorから移り、Task localとキャンセルを引き継ぎます。FoundationのファイルI/O自体は同期です。

`readAll(contentsOf:options:maxConcurrentReads:)`はTaskGroupで同時数を制限し、入力順に返します。失敗・親キャンセルで残りをキャンセルし、終了を待ってthrowします。同時数は全体メモリ上限ではありません。
キャンセルは展開・圧縮chunk、XML callback、スライド・要素境界で確認します。`async`の入口だけがキャンセルに応じ、同期の`write`などはキャンセル済みのTaskの中でも最後まで進みます。URL保存は一時fileへの分割書込境界とatomic確定直前に確認し、最後の確認後は成功し得ます。同名overloadの追加により、async文脈では既存呼出しにもawaitが必要になる場合があります。

`CodecSet.capabilities(for:)`の未宣言能力はunverified、未登録形式はnoCodecです。`preservationSummary`は原本bytes・パーツ数・現在のopaque要素数・読取時警告を展開なしで返します。詳細依存や変換可否の証明ではありません。

`capabilities.capability(for:operation:profile:)`は機能ID・操作・プロファイルが一致する宣言を返します。StrictとTransitionalは別々に照会し、未掲載はunverifiedです。宣言の根拠にした検査は、リポジトリの`docs/capabilities.json`にあります。

`ReadResult.warnings`と`WriteResult.warnings`は`SlideDiagnostic`の配列です。安定コード、read/write段階、処理内容、判明した機能IDと位置、件数を返します。位置のsourceElementはXML名等であり、モデルelementIDとは別です。


## ODPと選択reader

ODPは読取専用で、基本文字・図形・画像・表・ノートを投影し原本を保持します。named/masterの継承書式はモデルへ埋めず、SlideODPの書式索引で限定解決します。保存・変換は未提供です。

SlideReaderはsnapshotと不変索引を共有し、要求したスライドをSlideReadResultとして返します。PPTXは本文を選択解析します。ODPは索引作成時のXML全走査が必要です。AsyncSequenceはnext()ごとに1枚読み、先読みはしません。`access: .fileBacked()`は通常ZIP fileのdescriptorを保持して必要entryを読み、元fileの変更・置換を拒否します。cacheの上限は`ReaderCacheBudget`で指定し、既定は16MiB（圧縮bytesと展開済みパーツへ半分ずつ）です。ODPのXML/KeynoteのIWA索引走査は必要で、展開済みモデルのheap上限は保証しません。


## ID編集と文書単位の検査

editSlide(id:_:) / editElement(id:_:) / editText(_:)は仮の値を編集し、クロージャーの正常終了時だけ反映します。要素検索はgroup内も含みます。対象不在・重複ID・対象ID変更は拒否します。保存可否はwriterで別途検査します。

transaction(options:_:)は複数の編集をwriterで検査し、成功時だけ反映してWriteResultを返します。損失の扱いは`write`と同じで、ファイル保存は行いません。事前エンコードの時間とメモリが必要です。write/transactionの戻り値は警告を確認するか、明示的に`_ =`で破棄します。

Data入口のread/inspectとSlideReaderは明示formatを受けます。CodecSet.formats / contains / codec(for:)で登録を照会し、CodecSet.slideReaderのasync入口では索引構築も呼出元Actorから移します。SlideReader.assetとSavePlanを使うwriteにもasync overloadがあります。

URL保存は明示形式→元形式→PPTXで選び、拡張子によって変換しません。認識できる拡張子が出力形式と違う場合はoutputFormatMismatchで拒否し、保存先を変更しません。


## 表示用の直接値

`TextSpacing`は`.points`と`.percentage`（1が100%）を区別します。`ParagraphStyle`の行間と段落前後は、この一つの型で表します。`overlaying(_:)`は指定した属性だけを単位ごと上書きし、0を未指定へ変えません。文字枠・文書・マスターの既定の書式は、`NativeDetails`で継承前の値を読めます。

`TextField`は種類と保存済みの表示文字を持ちます。`TextFieldEvaluator`は、渡した日時・locale・timeZone・スライド番号から評価し、未知の種類や特殊な暦では保存済みの文字と診断を返します。評価は文書を変更しません。保存する更新では`cachedText`を書き換えます。`firstSlideNumber`と`slideNumber(for:)`は、非表示も含む現在の順序を使います。

自由曲線・効果・チャート・図解は、共通の値を`Element`で、元の値を`NativeDetails.Element`で読めます。DrawingMLの17演算と楕円弧は`GeometryEvaluator`で評価できます。チャートの欠けた点は`nil`で、0へ変えません。図解の表示用図形は保存済みのものを返し、自動配置しません。

自由曲線・効果・チャート・図解の変更と新規生成は、保存を拒否します。位置を変えたときは元のXMLを残します。マスターとレイアウトの要素のIDは、パーツのパスと組にして識別します。描画順、色の対応付け、themeOverrideの適用、文字の計測は呼出側の責務です。


塗り・切り抜き・チャート・レイアウト・画面切り替え・アニメーション・音声と動画は、変更して保存できます。コメントは読み取り専用です。ODPのセルの値と式は`NativeDetails.Element.table`で読めます。詳しくは<doc:display-values>を参照してください。

ODPの埋込MathMLは`NativeDetails.Element.equation`、段落内は`NativeDetails.TextRun.equation`から読みます。annotationは字句連結に含めません。custom-shapeの`NativeDetails.Element.enhancedGeometry`はviewBox、modifier、guide式、16種類のパス命令と数値/参照を返します。未知命令は原本と診断へ残し、GeometryEvaluator.evaluateでguide/path/text area/handleの式を元の座標領域で評価できます。外部参照取得・保存は提供しません。


## 現行Keynoteと暗号化文書

SlideKeynoteはネイティブIWAを読取専用で扱い、文書順・直接位置・文字run/style・画像・group・notes・数値Bezierパス・BNC v5の表セル・chart grid・build/chunk・transitionの確認済みsubsetを投影します。高度属性と未知型はreadKeynoteObjectsで原本wireを取得できます。Keynoteは索引時にIWA全体を走査し、保存は提供しません。

SlideDecryptは独立したproductです。password入口またはdecrypt関数がOOXML Agile/Standard、ODF AES、Keynote iwpv2 v2/f1を平文snapshotへ復号します。wrongPasswordとunsupportedEncryptionを区別し、KDF/サイズ/paddingを検査します。Agileは存在するHMAC、ODFはchecksumを検証します。Keynote stream末尾20bytesは未解釈で、全体認証を保証しません。復号snapshotの通常保存は平文であり、再暗号化は提供しません。


## 追加書式・workbook・旧形式

文字の外観・効果・立体の元の値は`NativeDetails.TextStyle`と`NativeDetails.TextBody`の`appearance`、ODFの3Dは`NativeDetails.Element.spatialGeometry`、3Dモデルの参照は`model3D`で読みます。`resolveElement`で3Dの継承値と出所を取得できます。

`NativeDetails.Chart.workbook`は内部XLSXまたはReadOptions.workbookProviderが明示供給したbytesを読み、保存済みセル値・型・formula/sourceを返します。`NativeDetails.ChartData`の`points`はchart cache、workbookPointsはworkbookから解決した値です。欠損cacheを0にせず、再計算しません。shared formula等の追加属性も原本に残します。

Keynoteの`NativeDetails.TableCell.nativeFormula`はTSCE tokenとcacheを別々に保持し、結合は`Table.merges`で返します。`NativeDetails.ChartAxis`はUFF/PreUFFの軸範囲・titleとnativePropertiesを返します。未解釈の複合属性はwire索引に残します。

SlideLegacyを単独リンクすると旧PPT、Keynote2 XML/plain/gzip、旧Impress SXIを読めます。未知図形/書式は原本と警告に保持し、全旧版・暗号化・保存には対応しません。
