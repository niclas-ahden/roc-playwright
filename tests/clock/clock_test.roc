app [main!] {
    pf: platform "https://github.com/niclas-ahden/basic-cli/releases/download/0.33.0/Fq5bDZLSFweKhmVmrg3pQQykCJmvqZsmijkN9fLwARv2.tar.zst",
    playwright: "../../package/main.roc",
    url: "https://github.com/niclas-ahden/roc-url/releases/download/0.7.1/AuBv5v9TGGUS4yRtC8tLEVyEr7MkaReZCeuu2sYANn8F.tar.zst",
    spec: "https://github.com/niclas-ahden/roc-spec/releases/download/0.7.1/GXr8UJ7VDaJ8HYykmVYtTjLs7X4bZeE9YDTzAHoVXFJ9.tar.zst",
}

import pf.Cmd
import pf.Duration
import pf.Env
import pf.OsStr
import playwright.Playwright
import url.Url
import spec.Assert
import spec.TestEnvironment

## The per-worker test-server URL, from the env the runner sets:
## http://$ROC_SPEC_HOST:($ROC_SPEC_BASE_PORT + $WORKER_INDEX)
worker_url! : {} => Url
worker_url! = |{}| {
    env = { env_var!: Env.var_str! }
    url_str =
        match TestEnvironment.worker_url!(env) {
            Ok(s) => s
            Err(_) => { crash "worker_url: ROC_SPEC_BASE_PORT or WORKER_INDEX missing or invalid (run via tests/run.roc)" }
        }
    # The runner builds this env, so the URL always parses and an Err here is
    # impossible.
    match Url.parse(url_str) {
        Ok(u) => u
        Err(_) => { crash "worker_url: unparseable server url" }
    }
}

## A clock installed before the page loads gives the page a fake time and
## fake timers. pause_at! pauses it, run_for! fires every timer due on the
## way, fast_forward! fires each due timer once, and set_system_time! and
## set_fixed_time! change what `Date` says.
main! : List(OsStr) => Try({}, _)
main! = |_args| {
    url = worker_url!({})
    { browser, page } = Playwright.launch_page_with!(
        { new: Cmd.new, os_str: OsStr.from_str, spawn!: Cmd.Command.spawn_leashed!, millis: Duration.millis },
        { timeout: TimeoutMilliseconds(5000) },
    )?
    clock = page.clock()
    clock.install_at!("2024-02-02T08:00:00Z")?
    # An installed clock keeps advancing with real time. A paused clock
    # advances only when the test advances it, so every time below is exact.
    # It is paused two hours ahead, since a clock cannot be paused at a
    # time it has already passed.
    clock.pause_at!("2024-02-02T10:00:00Z")?
    page.navigate!(Url.to_str(Url.append_path(url, ["clock-test"]).ok_or(url)))?

    Playwright.assert!(page.find("#loaded-at").has_text("2024-02-02T10:00:00.000Z"))?
    Playwright.assert!(page.find("#timeout").has_text("waiting"))?

    # The interval fires three times on the way. The 5 s timeout is not due
    # yet.
    clock.run_for!(Duration.seconds(3))?
    Playwright.assert!(page.find("#ticks").has_text("3"))?
    Playwright.assert!(page.find("#timeout").has_text("waiting"))?

    clock.run_for!(Duration.millis(2000))?
    Playwright.assert!(page.find("#timeout").has_text("fired"))?
    Playwright.assert!(page.find("#ticks").has_text("5"))?

    # Fast-forwarding ten seconds fires the interval only once.
    clock.fast_forward!(Duration.seconds(10))?
    Playwright.assert!(page.find("#ticks").has_text("6"))?

    # Playwright's clock takes 24.8 days at most in one step.
    match clock.fast_forward!(Duration.seconds(25 * 24 * 60 * 60)) {
        Err(ClockError(message)) => Assert.contains(message, "24.8 days") ? |e| TooFarMessage(e)
        _ => Err(FastForwardTooFarShouldFail)?
    }
    Assert.eq(page.evaluate!("new Date().toISOString()")?, "2024-02-02T10:00:15.000Z") ? |e| StillAtTheSameTime(e)

    # pause_at! moves the clock ahead and pauses it there. Like a
    # fast-forward, it fires the interval once on the way.
    clock.pause_at!("2024-02-02T10:00:30Z")?
    Assert.eq(page.evaluate!("new Date().toISOString()")?, "2024-02-02T10:00:30.000Z") ? |e| PausedAt(e)
    Playwright.assert!(page.find("#ticks").has_text("7"))?

    # A DateString is read by the driver, not by the compiler. One it
    # cannot read is an error and leaves the clock alone, and so is an
    # empty one.
    match clock.pause_at!(DateString("the day after tomorrow")) {
        Err(ClockError(message)) => Assert.contains(message, "Invalid date") ? |e| UnreadableTimeMessage(e)
        _ => Err(UnreadableTimeShouldFail)?
    }
    match clock.pause_at!(DateString("")) {
        Err(ClockError(message)) => Assert.contains(message, "Invalid date") ? |e| EmptyTimeMessage(e)
        _ => Err(EmptyTimeShouldFail)?
    }
    Assert.eq(page.evaluate!("new Date().toISOString()")?, "2024-02-02T10:00:30.000Z") ? |e| ClockLeftAlone(e)

    # It takes any form JavaScript's `Date` does.
    clock.pause_at!(DateString("Feb 2, 2024 10:00:45 UTC"))?
    Assert.eq(page.evaluate!("new Date().toISOString()")?, "2024-02-02T10:00:45.000Z") ? |e| PausedAtADateString(e)
    Playwright.assert!(page.find("#ticks").has_text("8"))?

    clock.set_system_time!(EpochMillis(1_893_456_000_000))?
    Assert.eq(page.evaluate!("new Date().toISOString()")?, "2030-01-01T00:00:00.000Z") ? |e| SystemTime(e)
    # Changing the date fires no timer, and the clock is still paused.
    Playwright.assert!(page.find("#ticks").has_text("8"))?

    # Resumed, the clock runs with real time again: the interval fires
    # without the test advancing anything.
    clock.resume!()?
    Playwright.assert!(page.find("#ticks").not_has_text("8"))?

    # A fixed time freezes what `Date` says and nothing else: the interval
    # goes on firing.
    clock.set_fixed_time!(EpochMillis(0))?
    Assert.eq(page.evaluate!("String(Date.now())")?, "0") ? |e| FixedTime(e)
    ticks = page.text_content!("#ticks")?
    Playwright.assert!(page.find("#ticks").not_has_text(ticks))?
    Assert.eq(page.evaluate!("String(Date.now())")?, "0") ? |e| FixedTimeStaysFixed(e)

    browser.close!()
}
