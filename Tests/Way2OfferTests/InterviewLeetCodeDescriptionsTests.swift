import Foundation
import Testing
@testable import Way2Offer

struct InterviewLeetCodeDescriptionsTests {
    @Test func handlesNestedAndWhitespaceOnlyStrongWithoutLeakingAsterisks() {
        let html = #"""
        <p>给定一个字符串 <code>s</code> ，请你找出其中不含有重复字符的&nbsp;<strong>最长 <span data-keyword="substring-nonempty">子串</span></strong><strong>&nbsp;</strong>的长度。</p>
        """#

        let blocks = InterviewLeetCodeDescriptions.parseBlocks(fromHTML: html)
        #expect(blocks == [
            .paragraph([
                .init(text: "给定一个字符串 "),
                .init(text: "s", code: true),
                .init(text: " ，请你找出其中不含有重复字符的 "),
                .init(text: "最长 子串", bold: true),
                .init(text: " 的长度。")
            ])
        ])
    }

    @Test func parsesImagesPreOrderedListsExampleBlocksAndSubscripts() {
        let html = #"""
        给你单链表的头节点 <code>head</code> ，单链表表示为：
        <pre>
        L<sub>0</sub> → L<sub>n - 1</sub> → L<sub>n</sub>
        </pre>
        <ol>
          <li>第一条规则 <code>2 * 10<sup>4</sup></code></li>
          <li>第二条规则</li>
        </ol>
        <div class="example-block">
        <p><span class="example-io"><b>输入：</b>s = "()"</span></p>
        <p><span class="example-io"><b>输出：</b>true</span></p>
        </div>
        <img alt="" src="https://assets.leetcode.com/uploads/2021/02/19/rev1ex1.jpg" />
        <ul>
          <li><code>-5000 &lt;= Node.val &lt;= 5000</code></li>
        </ul>
        """#

        let blocks = InterviewLeetCodeDescriptions.parseBlocks(fromHTML: html)
        #expect(blocks == [
            .paragraph([
                .init(text: "给你单链表的头节点 "),
                .init(text: "head", code: true),
                .init(text: " ，单链表表示为：")
            ]),
            .exampleBox([
                .init(text: "L₀ → Lₙ₋₁ → Lₙ")
            ]),
            .ordered(1, [
                .init(text: "第一条规则 "),
                .init(text: "2 * 10⁴", code: true)
            ]),
            .ordered(2, [
                .init(text: "第二条规则")
            ]),
            .exampleBox([
                .init(text: "输入：", bold: true),
                .init(text: "s = \"()\"\n"),
                .init(text: "输出：", bold: true),
                .init(text: "true")
            ]),
            .image(URL(string: "https://assets.leetcode.com/uploads/2021/02/19/rev1ex1.jpg")!),
            .bullet([
                .init(text: "-5000 <= Node.val <= 5000", code: true)
            ])
        ])
    }

    @Test func extractsSlugFromDirectFieldOrLeetCodeURLAndCachesToDisk() {
        let direct = InterviewQuestion(raw: ["id": .string("CT-001"), "section": .string("算法"), "slug": .string("lru-cache")])
        #expect(direct.leetcodeSlug == "lru-cache")

        let fromURL = InterviewQuestion(raw: [
            "id": .string("CT-002"),
            "section": .string("算法"),
            "external_url": .string("https://leetcode.cn/problems/two-sum/description/")
        ])
        #expect(fromURL.leetcodeSlug == "two-sum")

        let supplement = InterviewQuestion(raw: [
            "id": .string("CT-999"),
            "section": .string("算法"),
            "external_url": .string("https://mp.weixin.qq.com/s/example")
        ])
        #expect(supplement.leetcodeSlug.isEmpty)

        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("w2o-lc-cache-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tmp) }
        InterviewLeetCodeDescriptions.saveCache(["lru-cache": "<p>test</p>"], libraryRoot: tmp)
        #expect(InterviewLeetCodeDescriptions.loadCache(libraryRoot: tmp) == ["lru-cache": "<p>test</p>"])
    }
}
