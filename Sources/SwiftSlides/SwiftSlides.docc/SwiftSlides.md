# ``SwiftSlides``

提案書・分析資料を、形式中立のSendable値モデルで作成し、PowerPointファイルを読み書きします。

## Overview

PPTX/PPTM/POTX/PPSXの読み取りと保存、図形・線・フォント・文字書式・表・レイアウトを提供します。
Swift 6.4のasync/await・`@concurrent`・構造化TaskGroupによる非同期I/O、一括読取、協調キャンセルを提供します。
ODPの読み書きと、Keynoteの読み取り・交換形式（`.keyx`）への書き出しを提供します。PPTXの限定継承解決はresolveElement、復号は別製品SlideDecryptで扱います。描画・文字計測・全機能の意味解釈は提供しません。
詳しい境界は[対応表](https://github.com/nanbu/SwiftSlides#対応範囲)を、1.xの間に守る範囲は[安定性](https://github.com/nanbu/SwiftSlides/blob/main/docs/api-stability.md)を参照してください。

```swift
import Foundation
import SwiftSlides
var slide = Slide()
slide.addText("提案資料", frame: Rect(x: 40, y: 30, width: 800, height: 60),
    style: TextStyle(font: Font(size: 30), bold: true))
let presentation = Presentation(slides: [slide])
let result = try presentation.write(to: URL(filePath: "proposal.pptx"))
print(result.warnings)
```

## Topics

### ガイド

- <doc:Reading>
- <doc:Cookbook>
- <doc:display-values>

### 読み取りと保存

- ``Presentation``
- ``PresentationSummary``
- ``PresentationFormat``
- ``ReadOptions``
- ``InspectOptions``
- ``WriteOptions``
- ``LossPolicy``
- ``ReadResult``
- ``WriteResult``
- ``SlideError``
- ``PackageLimits``
- ``Metadata``
- ``CustomProperty``
- ``SlideSection``
- ``SlideShowSettings``
- ``PrintSettings``
- ``PreservationSummary``
- ``SavePlan``
- ``SavePartAction``
- ``SlideImportOptions``
- ``Asset``
- ``FileTarget``

### スライドと要素

- ``Slide``
- ``Element``
- ``Shape``
- ``Connector``
- ``Group``
- ``OpaqueContent``
- ``Placeholder``
- ``PlaceholderSelector``
- ``Layout``
- ``Point``
- ``Rect``
- ``Size``
- ``Insets``

### 図形・塗り・線・効果

- ``ShapeGeometry``
- ``ShapePath``
- ``ShapeMerge``
- ``PathPoint``
- ``Fill``
- ``GradientFill``
- ``PatternFill``
- ``ImageFill``
- ``Stroke``
- ``Arrowhead``
- ``Effects``
- ``Shadow``
- ``InnerShadow``
- ``Glow``
- ``Reflection``

### 色

- ``Color``
- ``ColorValue``
- ``ColorBase``
- ``ColorTransform``
- ``ColorResolver``
- ``ColorResolution``
- ``ResolvedColor``

### 画像・メディア・立体

- ``Image``
- ``Media``
- ``Model3D``
- ``Scene3D``
- ``Shape3D``
- ``Bevel``

### 文字とフォント

- ``TextBody``
- ``Paragraph``
- ``TextRun``
- ``TextPosition``
- ``TextStyle``
- ``Font``
- ``Underline``
- ``ParagraphStyle``
- ``TextSpacing``
- ``TextAlignment``
- ``VerticalAlignment``
- ``TabStop``
- ``Bullet``
- ``TextWarp``
- ``Ruby``
- ``Link``
- ``TextLevelStyle``
- ``TextField``
- ``TextFieldContext``
- ``TextFieldEvaluator``
- ``TextFieldEvaluation``
- ``Equation``
- ``MathExpression``

### 表・チャート・図解

- ``Table``
- ``TableCell``
- ``TableRange``
- ``TableStyle``
- ``CellBorders``
- ``Chart``
- ``Diagram``
- ``ShapeDiagram``

### マスター・レイアウト・テーマ

- ``SlideMaster``
- ``SlideLayout``
- ``LayoutSelector``
- ``Theme``
- ``ThemeColor``
- ``ThemeColors``

### 画面切り替え・アニメーション・コメント

- ``SlideTransition``
- ``SlideAnimation``
- ``SlideEdge``
- ``SlideComment``
- ``CommentStyle``

### 元形式の値

- ``NativeDetails``
- ``SourceXMLNode``
- ``SourceXMLReadResult``
- ``ElementStyleResolution``
- ``StyleOrigin``
- ``PackagePart``
- ``PackageGraph``
- ``PackageReference``
- ``PartReference``
- ``ReferenceLocation``
- ``SourceIdentity``
- ``CustomGeometry``
- ``GeometryPath``
- ``PathCommand``
- ``GeometryPoint``
- ``GeometryGuide``
- ``GeometryEvaluator``
- ``EnhancedGeometry``
- ``TableCellValue``
- ``CellFormula``
- ``WorkbookData``
- ``WorkbookDataReader``
- ``Model3DReader``

### 一枚ずつの読み取り

- ``SlideReader``
- ``SlideReadResult``
- ``SlideDescriptor``
- ``SlideSelection``
- ``ReaderCacheBudget``
- ``ReadingCacheStatistics``

### コーデックと対応状況

- ``Codec``
- ``CodecSet``
- ``PresentationCodec``
- ``PreservationInspectingCodec``
- ``SlideImportingCodec``
- ``SlideReadingCodec``
- ``FileSlideReadingCodec``
- ``PresentationSlideSource``
- ``CodecCapabilities``
- ``CapabilityOperation``
- ``CapabilityStatus``
- ``FeatureID``
- ``CapabilityProfile``
- ``FeatureCapability``

### 診断

- ``SlideDiagnostic``
- ``DiagnosticCode``
- ``DiagnosticLocation``
- ``DiagnosticStage``
- ``DiagnosticSeverity``
- ``DiagnosticAction``
