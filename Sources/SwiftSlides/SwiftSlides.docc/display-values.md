# 表示用の情報を読む

SwiftSlidesは、編集できるモデルと、元形式だけにある詳細な値を分けて提供する。詳細な値は`nativeDetails(ofElement:onSlide:)`で、原本のXMLは`sourceXML(ofElement:onSlide:)`で読む。PPTXの限定継承解決はresolveElementで明示的に行う。文字測定、ピクセル描画、ぼかし、グラフの描画は呼出側で実行する。API契約の正典は[実装仕様](https://github.com/nanbu/SwiftSlides/blob/main/docs/implementation-spec.md#表示用の直接値の投影)。

| 提案 | 判断 | 今回の範囲 |
|---|---|---|
| A 単位付き間隔 | 採用 | points / percentage、明示的0、属性ごとのoverlay、直接値・文字既定、基本保存 |
| B フィールド | 採用 | ID / type / cache / 書式、番号・Gregorian日時の明示評価、基本保存 |
| C 色変換 | 採用、解決は限定 | 基本色と順序付き変換を保持。初期の実効値計算はsRGB / scheme / phClrと透明度系 |
| D master / layout | 採用 | 共通Element、表・画像、参照鎖、文字既定、色map、showMasterSp、背景参照、themeOverride |
| E 自由曲線 | 採用、数値パスを優先 | move / line / quadratic / cubic / close。arc / guide式は保持と診断 |
| F 影 | 採用 | 外側の影の直接値、effectRef、テーマeffect style。合成は呼出側 |
| G チャート | 採用、cacheを優先。0.4.0から作成・変更も保存 | 2D bar / line / pieを中心に系列、疎な点列、cache / literal / formula、軸、タイトル、凡例、元XML |
| H SmartArt | 採用、保存済みdrawingを優先 | 関連パーツとデータ文字、保存済み図形・文字・接続線を共通Elementへ投影 |
| I 高度な機能 | 一部の読取を追加 | 追加の色計算、guide評価、円弧評価、内側の影等の合成、追加チャート。自動SmartArt配置・3D・アニメーション再生は後続。遷移とtimingの構造は以下のAPIで取得 |

色変換は順序ごと保存できる。自由曲線・効果は0.3.0、チャートは0.4.0、master / layoutとテーマは0.5.0から作成・変更を保存できる。図解は読み取り専用で、変更は保存を拒否する。位置など別の値の編集では、元のXMLを残す。`NativeDetails`の値は原本の写しで、モデルを変更しても変わらない。

## 間隔とフィールド

`ParagraphStyle`の`lineSpacing` / `spaceBefore` / `spaceAfter`は`TextSpacing`で、`.points(_:)`と`.percentage(_:)`（1.2が120%）を区別する。`nil`は継承、0は明示的な0を表す。`overlaying(_:)`は指定した属性だけを単位ごと上書きする。割合の段落余白は、描画する側が測った行の高さへ掛ける。

`TextFieldEvaluator.evaluate(_:context:)`は評価結果と診断を返し、runや原本を更新しない。保存する場合は`TextField.cachedText`を新しい表示値へ変更する。`slideNumber(for:)`は非表示も含む現在の順序と`firstSlideNumber`から番号を求める。未知type、不正ID、特殊暦、無効なタイムゾーンはキャッシュへ戻る。`datetime`は明示されたlocaleのshort date/timeを使う。

日時形式は[Microsoftのfld仕様](https://learn.microsoft.com/en-us/openspecs/office_standards/ms-oi29500/209a8afb-4ce6-4ad9-ad6b-f18da263502e)を根拠とする。各OS・localeでのOfficeとの完全一致は未検証。

## 継承元と色

マスターとレイアウトは`Presentation.masters`にあり、スライドは`Slide.layoutID`でレイアウトを指す。色map・背景の参照・themeOverride・プレースホルダーの番号など、元の値は`nativeDetails(ofMaster:)`と`nativeDetails(ofLayout:)`で読む。継承した要素やサンプル文字をスライドへ追加しない。描画順、マスターの図形を表示するか、番号の曖昧さの扱いは呼出側で判断する。

`nativeDetails()`の`themes`は通常のテーマとthemeOverrideを含み、`isOverride`で区別できる。適用するthemeと色mapは呼出側が選ぶ。テーマ定義側の変換を適用してから使用箇所の変換を適用する。system色はfallbackを保持するが、初期Resolverは実効色として代用しない。

色変換を持つ色は`Color.value`で返す。`lightened(by:)`・`darkened(by:)`・`opacity(_:)`でも作れる。`ColorResolver`は解決できない基本値・変換を含む場合にcolor=nilと診断を返す。色変換をRGB文字列へ焼き込まない。XMLの順序と透明度のclampは[DrawingML Primer](https://download.microsoft.com/download/e/1/4/e14fb96f-83b8-4a2a-84db-7fa8acbe061a/Office%20Open%20XML%20Part%203%20-%20Primer.pdf)に従う。

## チャートとSmartArt

`Element.chart`は種類・系列・カテゴリ・軸・タイトル・凡例を返す。値のない点は`nil`で、0へ補わない。点別書式・近似曲線・誤差範囲も返す。参照式、数値にできない字句、手動の配置などの細部は`NativeDetails.Element.chart`と`sourceXML(ofElement:onSlide:)`で読む。外部データ・埋込workbookは自動取得・再計算しない。

`Element.diagram`は項目の木を返す。保存済みの表示用図形は`NativeDetails.Element.diagram`の`elements`にあり、座標はローカル。`drawingFrame` / `drawingChildFrame`から親への配置を行う。表示用図形がない場合は項目の文字と診断だけを使い、自動配置を原本再現とみなさない。Office drawing拡張の根拠は[MS-ODRAWXML](https://learn.microsoft.com/en-us/openspecs/office_standards/ms-odrawxml/06cff208-c6e1-4db7-bb68-665135e5f0de)。

合成fixtureは構文・値・保存境界を検証する。実PowerPoint・Keynote・LibreOfficeでのピクセル一致、フォント測定、全チャート・SmartArtの互換性はこの検証の対象外。


## 塗り・画像・表・メディア・コメント

`Fill.gradient`は順序付きの色の区切りと色変換・角度（度）、`Fill.pattern`は模様の種類と前景・背景色、`Fill.image`は画像と切り抜き・並べ方を返す。画像の参照がない塗りは、モデルでは`nil`になる。省略された値、所在part、path内の矩形などは`NativeDetails.Element.fill`で読む。`Image.crop`は1が100%で、負値も原本どおり。省略された辺は0とする。

`TableCell.borders`は四辺と対角線を持つ`CellBorders`で、`nil`は表のスタイルからの継承、`Stroke.none`は明示的な「なし」を表す。罫線は単色・グラデーション・模様で作成・変更して保存できる。セルの一部だけを変えたとき、ほかの罫線と未対応の属性は残る。

ODPの`TableCell.value`と`formula`は、表示文字とは別に`NativeDetails.Element.table`から読む。number/booleanは解釈できる場合だけ値を返す。日付・時間・式の評価、表示書式の推測はしない。

`Slide.transition`は画面切り替えの種類・時間・進み方、`Slide.animations`は再生順の項目を対象・開始条件とともに返す。解釈していない効果は`.unmodeled`になる。元の効果名・属性・時間構造は`nativeDetails(ofSlide:)`の`transition`と`timing`で読む。作れる形と一致した効果は型付きの値になり、変更も保存できる。再生と、効果の評価は提供しない。

`Element.media`は音声・動画の参照を返し、内部のbytesは`asset(at:)`で取得する。外部の参照は取得しない。`Slide.comments`は従来形式と新形式のコメントを、作者・本文・返信・日時・位置（pt）とともに一つの型で返す。解釈していない内容は`NativeDetails.NativeFeatureDescriptor`と診断で示す。

塗り・効果・画像の切り抜きは変更して保存できる。画面切り替え、アニメーション、埋込の音声・動画は0.6.0から作成・変更を保存できる。コメントは読み取り専用。`scripts/verify-advanced-reading.py`が公開CLIの値をPython標準XML parserで照合する。アプリの再保存で削られた値は復元しない。

## 追加の読み取り入口

PPTXの数式は`TextRun.equation`で段落内の位置を返す。構造は`NativeDetails.TextRun.equation`にあり、OMMLの分数・根号・添字・総和・行列等を、引数境界付きの`EquationNode`として返す。段落内のrun順を保ち、`source`には未知書式とAlternateContentの未選択Choice/Fallbackも残す。`run.text`と`lexicalText`はtextノードを連結した字句であり、分数線・総和記号等を補った線形式ではない。計算・LaTeX変換・描画は提供しない。同じ段落の文字を変えても元の数式は残り、数式のrunを取り除いた保存もできる。数式の作成・変更・別の段落への移動は拒否する。

PPTXの`NativeDetails.Element.scene3D`は直接camera preset/FOV/zoom・camera/lightの回転・light rig/direction、`shape3D`は深さ・押出し・輪郭幅・材質・上下bevel・色を返す。寸法はpt、角度は度、zoomは100%=1、省略はnil。backdropと未知属性は各`source`を参照する。明示resolveElementの継承、model3D資源参照と文字3Dを追加。chartの3D view・壁・床は`NativeDetails.Chart`にある。描画は対象外で、投影の変更・新規保存は拒否する。合成fixtureと独立XML照合による限定検査であり、実アプリ互換性は未検証。

`resolveElement(slideID:elementID:)`はlayout/masterのplaceholderとtheme matrix/fontの限定継承、background、colorMap、theme、属性ごとのoriginsを返す。元Elementを変えず、未知・曖昧参照をdiagnosticsに残す。`NativeDetails.Chart`は散布図・バブルの値、多段カテゴリ、書式の構造を持つ。新形式コメントのrich textとanchorは`NativeDetails.Slide.commentThreads`で読む。

`readSourceXML(at:)`と`NativeDetails.Element.sourceProperties`は名前空間・属性・mixed contentを保持する全XML構造の入口であり、全属性の意味解釈を保証しない。ODPの時間木・media・annotationは共通モデル、3Dや未知拡張はこの構造とNativeFeatureDescriptorで読む。KeynoteはSlideKeynoteのreadKeynoteObjectsから型・順序付きfield・object/data参照・原本bytesを読む。未知型を空の対応済み要素に変えない。

ODPの数式は`NativeDetails.Element.equation`、段落内は`NativeDetails.TextRun.equation`に`Dialect.mathML`として返す。分数・根号・添字・上下限・行列を元の子順で取得でき、引数はMathML要素内の位置で区別する。`lexicalText`はtokenの字句連結で、annotationの原式テキストやannotation-xmlを重ねて含めない。内部objectのMathMLと直接inline MathMLを読み、frameのpreviewはsourcePropertiesに残す。未知/Content MathMLは原本と診断へ残し、外部objectを取得しない。

ODP custom-shapeの`NativeDetails.Element.enhancedGeometry`はtype・viewBox・modifier・guide式・text area・鏡像指定とパスを返す。`EnhancedPathCommand.Kind`は16命令を区別し、引数の`GeometryOperand`は数値・modifier添字・guide参照を区別する。moveの複数組は最初がmove、残りがlineを意味する。角度付きellipseの角度はODFの度、座標はviewBox内の値。guideを評価したpt座標へ変換しない。pathの省略/未解決はnil、明示空は空配列で、未知命令は原本と診断で確認する。変形は`NativeDetails.Element.transform2D`で読む。独自engineは明示geometryProviderが未供給の場合にopaqueと原本・診断を維持する。

両モデルは不変の原本データを共有する値型で、JSONの構造と値比較を維持する。保存・変換・数式計算・geometry評価・描画は追加しない。検証はODF 1.3合成fixture、破損拒否、独立XML照合、公開consumerに限定し、実アプリ互換性は未検証。


`NativeDetails`には、文字の外観、DrawingMLの効果、ODFの3D、Keynoteのセル式、チャートの埋込ブックの値もある。GeometryEvaluatorはODF guideとhandle位置を元座標で評価し、変換/保存へ自動反映しない。`NativeDetails.ChartData`の`workbookPoints`とキャッシュは独立し、外部workbookは明示providerからだけ受け取る。式の再計算と描画は行わない。
