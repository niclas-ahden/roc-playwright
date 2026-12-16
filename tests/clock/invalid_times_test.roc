app [main!] {
    pf: platform "https://github.com/niclas-ahden/basic-cli/releases/download/0.33.0/Fq5bDZLSFweKhmVmrg3pQQykCJmvqZsmijkN9fLwARv2.tar.zst",
}

import pf.Cmd
import pf.OsStr
import pf.Stdout

shape = "Write a date like \"2024-02-02\", or a date and time like \"2024-02-02T08:00\", \"2024-02-02T08:00:00Z\" or \"2024-02-02T08:00:00.000+01:00\"."

## Each definition of tests/clock/invalid_times.roc, with the message the
## compiler has to show at it.
expected_errors : List({ name : Str, message : Str })
expected_errors = [
    { name: "empty", message: shape },
    { name: "words", message: shape },
    { name: "another_format", message: shape },
    { name: "space_for_t", message: shape },
    { name: "offset_without_colon", message: shape },
    { name: "month_13", message: "There is no month 13." },
    { name: "february_30", message: "There is no day 30 in month 2 of the year 2023." },
    { name: "february_29_outside_a_leap_year", message: "There is no day 29 in month 2 of the year 2023." },
    { name: "hour_24", message: "There is no hour 24. A day ends at 23:59." },
    { name: "minute_60", message: "There is no minute 60." },
    { name: "second_60", message: "There is no second 60." },
    { name: "offset_of_a_day", message: "There is no offset of 24 hours and 0 minutes." },
]

## A [ClockTime] literal that is not a time is a compile error: `roc check`
## rejects every definition of tests/clock/invalid_times.roc, each with its
## own message, and nothing else in that file.
main! : List(OsStr) => Try({}, _)
main! = |_args| {
    ran = Cmd.new("roc").args(["check", "tests/clock/invalid_times.roc"]).run!()?
    output = "${ran.stdout_utf8_lossy()}${ran.stderr_utf8_lossy()}"
    if ran.status == Exited(0) {
        return Err(InvalidTimesCompiled)
    }

    # Long messages wrap onto indented lines.
    blocks = output.split_on("── ✗ invalid string").drop_first(1)
    # WORKAROUND: The errors below carry the name alone, and the compiler's
    # output is printed before them. An error that carries `block` or
    # `output` too makes the program crash at run time with "hit a runtime
    # error" on Roc 0.1.0, see https://github.com/roc-lang/roc/issues/13960.
    # Roc a77a2b2 has the fix. Put them in the errors once the fix is in a
    # Roc release.
    for { name, message } in expected_errors {
        match blocks.find_first(|block| block.contains("\n${name} = ")) {
            Ok(block) =>
                if !Str.join_with(block.split_on("\n").map(|line| line.trim()), " ").contains(message) {
                    Stdout.line!(output)?
                    return Err(WrongMessage(name))
                }
            Err(_) => {
                Stdout.line!(output)?
                return Err(NotRejected(name))
            }
        }
    }
    if blocks.len() != expected_errors.len() {
        Stdout.line!(output)?
        return Err(WrongErrorCount({ expected: expected_errors.len(), got: blocks.len() }))
    }
    Ok({})
}
