# Test Kinds - how to write a property, a differential and an end-to-end test on Android

Ships with the runtime (ADR-069). A criterion's `Proof:` starts with its kind: `[property]`, `[differential]`,
`[differential:paths]` or `[e2e]`. `ENGINE.md` section 5 says which to choose. This file says how to write it. Read
the section of your kind only. Every snippet below was run on 2026-12-17, green on right code and red on wrong code.

## Property

A rule that holds for every input of a plain function. Never one that starts Robolectric, draws or needs a device.

Setup (run in JUnit 4 suites on Kotlin 2.2.10 and 2.4.21; needs Kotlin 2.2 and JDK 11):

```toml
[versions]
kotest = "6.2.7"

[libraries]
kotest-property = { group = "io.kotest", name = "kotest-property", version.ref = "kotest" }
```

`testImplementation(libs.kotest.property)` in the module. Nothing else: the tests stay JUnit 4 classes, with no Kotest
runner and no `useJUnitPlatform()`. On a Kotlin older than 2.2 do not add it: loop over a written list of boundary
values in a plain JUnit test instead, and say so in your report.

```kotlin
class BillSplitTest {

    private val config = PropTestConfig(seed = 20261217L, iterations = 1000)
    private val totals = Arb.choice(Arb.long(range = 0L..100_000_000L), Arb.long(range = 0L..60L))
    private val people = Arb.choice(Arb.int(range = 1..50), Arb.int(range = 1..3))

    @Test
    fun parts_always_add_up_to_the_total() {
        runBlocking {
            checkAll(config, totals, people, property = { total, count ->
                val parts = splitBill(total = total, people = count)
                assertEquals(total, parts.sum())
                assertTrue("parts of $total for $count: $parts", parts.max() - parts.min() <= 1L)
            })
        }
    }
}
```

- **Draw around every value where behaviour switches.** A formatter that writes `1024.0 KB` for 1,048,575 bytes
  passed 1,000 uniformly random sizes. Sizes drawn around each boundary failed it on the sixth:
  `checkAll(config, Arb.element(1_024L, 1_048_576L, 1_073_741_824L), Arb.long(range = -64L..64L), property = { edge, step -> ... })`.
- **Fix the seed.** The same code then gives the same result on every run, and nothing is stored outside the repository.
- **Write the `@Test` as a block body.** `fun t() = runBlocking { ... }` returns a value, and JUnit 4 refuses it.
- **A failure prints the arguments, shrunk.** `Arb.element`, `Arb.int` and `Arb.long` shrink; `Arb.choice` does not.
  Add the failing input as a named example, then fix the code.
- **A check that a boundary was drawn leaves out the inputs that always meet it.** "Some draw had remainder = people - 1"
  is true of every bill for 1 person, so it stayed green whatever was drawn: ask for `people >= 2` too.
- **Assert the rule, not a copy of the code.** "The parts add up to the total" can fail. Computing the parts again the
  same way in the test cannot.

## Differential: the old output

The criterion says something stays as it was. Two tasks, in two Phases:

1. **Record.** You write the inputs and the test, and touch no production file. The first run writes the recording and
   fails on purpose, the second compares. Both are the Iteration's to run.
2. **Change.** Another Worker changes the code. The recording is not in its scope.

```kotlin
fun assertMatchesRecording(name: String, actual: String) {
    val file = File("src/test/resources/recordings/$name.txt")
    if (!file.exists()) {
        file.parentFile?.mkdirs()
        file.writeText(text = actual)
        fail("Recorded $name from the code as it is now. Run the test again.")
    }
    assertEquals(file.readText().replace(oldValue = "\r\n", newValue = "\n"), actual)
}

class FileSizeRecordingTest {

    private val sizes = listOf(0L, 1L, 1_023L, 1_024L, 1_048_575L, 1_048_576L, 5_368_709_120L)

    private fun output(sizes: List<Long>): String =
        sizes.joinToString(separator = "\n", transform = { size -> "$size -> ${formatFileSize(bytes = size)}" })

    @Test
    fun every_size_reads_as_it_did() {
        assertMatchesRecording(name = "file-size", actual = output(sizes = sizes))
    }

    @Test
    fun another_size_reads_differently() {
        assertNotEquals(output(sizes = listOf(1_024L)), output(sizes = listOf(2_048L)))
    }
}
```

- **The second test is not optional.** It shows that the comparison can fail. Change an input that must change the
  output, or a default that must matter.
- **Record what a person could read**: one line per input. For pixels, record a hash and a few sampled values.
- **Never delete a recording to get a green test.** The gate compares its commit with the change it guards.
- A screen's look is Roborazzi's (`roborazzi.md`), not a recording's.

## Differential: two paths

Two ways through the app must agree, such as a live preview and the saved file. Nothing is recorded: call both
production entry points in one test and compare. Use an input on which each path really does its own work (a photo
larger than the preview, a cropped one), and add the case that must differ.

## End to end

On the JVM, drive the real Activity as `roborazzi.md` shows. On a device, the Verifier writes a Journey.

- **Assert the result, not the tap.** Three picture styles once gave one picture while 690 tests were green: every
  test checked that the style was selected. Compare what came out.
- **Start from the state the Proof names**, as a user would, with the permission not yet granted if it says so.
- **Give one input an unusual size, shape or length.** A 1333-pixel-wide photo broke a tool that every 2400-pixel
  test photo passed.
