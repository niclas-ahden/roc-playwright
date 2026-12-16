## Times that must not compile. tests/clock/invalid_times_test.roc runs
## `roc check` on this file and expects it to fail with every message listed
## there, each at its definition.
app [main!] {
    pf: platform "https://github.com/niclas-ahden/basic-cli/releases/download/0.33.0/Fq5bDZLSFweKhmVmrg3pQQykCJmvqZsmijkN9fLwARv2.tar.zst",
    playwright: "../../package/main.roc",
}

import pf.Stdout
import playwright.Playwright

main! = |_args| Stdout.line!("This file must not compile.")

empty : Playwright.ClockTime
empty = ""

words : Playwright.ClockTime
words = "the day after tomorrow"

another_format : Playwright.ClockTime
another_format = "Feb 2, 2024"

space_for_t : Playwright.ClockTime
space_for_t = "2024-02-02 08:00"

offset_without_colon : Playwright.ClockTime
offset_without_colon = "2024-02-02T08:00+0100"

month_13 : Playwright.ClockTime
month_13 = "2024-13-01"

february_30 : Playwright.ClockTime
february_30 = "2023-02-30"

february_29_outside_a_leap_year : Playwright.ClockTime
february_29_outside_a_leap_year = "2023-02-29"

hour_24 : Playwright.ClockTime
hour_24 = "2024-02-02T24:00"

minute_60 : Playwright.ClockTime
minute_60 = "2024-02-02T08:60"

second_60 : Playwright.ClockTime
second_60 = "2024-02-02T08:00:60Z"

offset_of_a_day : Playwright.ClockTime
offset_of_a_day = "2024-02-02T08:00+24:00"
