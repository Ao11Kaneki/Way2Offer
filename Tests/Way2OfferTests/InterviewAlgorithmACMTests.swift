import Foundation
import Testing
@testable import Way2Offer

struct InterviewAlgorithmACMTests {
    @Test func detectsCoreCodeVsACMModeAccurately() {
        let cppCore = """
        class Solution {
        public:
            vector<int> sortArray(vector<int>& nums) {
                sort(nums.begin(), nums.end());
                return nums;
            }
        };
        """
        let javaCore = """
        class Solution {
            public int[] twoSum(int[] nums, int target) { return new int[]{}; }
        }
        """
        let pyCore = """
        class Solution:
            def twoSum(self, nums: List[int], target: int) -> List[int]:
                return []
        """
        let cppACM = """
        #include <bits/stdc++.h>
        using namespace std;
        int main() {
            int n; cin >> n;
            return 0;
        }
        """
        let javaACM = """
        import java.util.*;
        public class Main {
            public static void main(String[] args) {
                Scanner sc = new Scanner(System.in);
            }
        }
        """
        let pyACM = """
        import sys
        data = sys.stdin.read().split()
        print(data)
        """
        let goACM = """
        package main
        import "fmt"
        func main() {
            var n int
            fmt.Scan(&n)
        }
        """

        #expect(!InterviewAlgorithmACM.looksLikeACM(cppCore))
        #expect(!InterviewAlgorithmACM.looksLikeACM(javaCore))
        #expect(!InterviewAlgorithmACM.looksLikeACM(pyCore))
        #expect(InterviewAlgorithmACM.looksLikeACM(cppACM))
        #expect(InterviewAlgorithmACM.looksLikeACM(javaACM))
        #expect(InterviewAlgorithmACM.looksLikeACM(pyACM))
        #expect(InterviewAlgorithmACM.looksLikeACM(goACM))
    }

    @Test func extractsCodeFromMarkdownFencesAndPlainText() {
        let fenced = """
        ```cpp
        // 输入：n 与数组
        #include <iostream>
        int main() { return 0; }
        ```
        """
        #expect(InterviewAlgorithmACM.extractCode(from: fenced) == "// 输入：n 与数组\n#include <iostream>\nint main() { return 0; }")

        let plain = "int main() { return 0; }\n"
        #expect(InterviewAlgorithmACM.extractCode(from: plain) == "int main() { return 0; }")
    }

    @Test func algorithmSolutionRoundTripsOptionalACMCodeAndPassesBankValidation() throws {
        let sol = InterviewAlgorithmSolution(
            id: "sol-1",
            name: "快速排序",
            note: "O(n log n)",
            code: "class Solution {}",
            acmCode: "int main() { return 0; }"
        )
        let decoded = try #require(InterviewAlgorithmSolution(raw: sol.record))
        #expect(decoded == sol)

        let bank: InterviewRecord = [
            "schema_version": .number(2),
            "projects": .array([]),
            "questions": .array([
                .object([
                    "id": .string("CT-001"),
                    "title": .string("排序数组"),
                    "section": .string("算法"),
                    "topic": .string("排序"),
                    "solutions": .array([.object(sol.record)])
                ])
            ])
        ]
        try InterviewLibrary.validate(bank)
    }
}
