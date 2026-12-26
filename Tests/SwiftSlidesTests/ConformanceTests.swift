import Foundation
import Testing
import SlideODP
@testable import SlideCore
import SwiftSlides

@Test func errorsDescribeThemselvesThroughFoundation() {
    let error: any Error = SlideError.slideNotFound(id: "s1")
    #expect(error.localizedDescription == SlideError.slideNotFound(id: "s1").description)
    #expect(PresentationFormat.allCases.count == 10 && PresentationFormat.allCases.contains(.keyx))
}

@Test func modelValuesWorkInSetsAndDictionaries() throws {
    let red = Color.rgb("FF0000")
    #expect([red: 1, .theme(.accent1): 2][red] == 1)
    #expect(Set([Rect(x: 0, y: 0, width: 1, height: 1), Rect(x: 0, y: 0, width: 1, height: 1)]).count == 1)
    for name in ["python-pptx.pptx", "styles.odp", "reading-models.pptx"] {
        // 別々に読んだ値は箱を共有しないので、同一性ではなく中身で決まることが分かる。
        let first = try Presentation(data: fixture(name)), second = try Presentation(data: fixture(name))
        #expect(first.slides == second.slides && Set(first.slides) == Set(second.slides) && first.masters.map(\.hashValue) == second.masters.map(\.hashValue))
    }
}

@Test func presentationsCompareContentAndSource() throws {
    let data = try fixture(), original = try Presentation(data: data)
    #expect(try Presentation(data: data) == original)
    var edited = original; edited.slides[0].name = "変更"
    #expect(edited != original)
    edited.slides[0].name = original.slides[0].name
    #expect(edited == original)
    #expect(try edited.write(using: original.planWrite()).data == data)
    // 内容が同じでも、保存に使う原本が違えば等しくない。
    var fresh = Presentation(size: original.size, slides: original.slides, metadata: original.metadata); fresh.masters = original.masters
    #expect(fresh != original)
    var unsigned = original; unsigned.removesSignatures = true
    #expect(unsigned != original)
    let withoutNotes = try Presentation.read(data, options: .init(includesNotes: false)).presentation
    var clearedNotes = original; for index in clearedNotes.slides.indices { clearedNotes.slides[index].notes = nil }
    #expect(withoutNotes.slides == clearedNotes.slides && withoutNotes != clearedNotes)
    #expect(Presentation() != Presentation(slides: [Slide()]))
}

@Test func renamedDashesKeepTheirStoredWords() throws {
    let words = ["solid", "dot", "dash", "lgDash", "dashDot", "lgDashDot", "lgDashDotDot", "sysDash", "sysDot", "sysDashDot", "sysDashDotDot"]
    let dashes: [Stroke.Dash] = [.solid, .dot, .dash, .longDash, .dashDot, .longDashDot, .longDashDotDot, .systemDash, .systemDot, .systemDashDot, .systemDashDotDot]
    #expect(dashes.map(\.rawValue) == words)
    #expect(try JSONDecoder().decode([Stroke.Dash].self, from: JSONEncoder().encode(words)) == dashes)
}
