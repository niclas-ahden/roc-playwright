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
import playwright.Playwright exposing [assert!]
import url.Url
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

hold = [{ pattern: "**/api/greeting", method: AnyMethod, action: Hold }]

## The fake clock and with_routes! together: a request the page fires on a
## timer is held when the block's clock runs that timer, and release! keeps
## its own time while the page's clock is paused.
main! : List(OsStr) => Try({}, _)
main! = |_args| {
    url = worker_url!({})
    { browser, page } = Playwright.launch_page_with!(
        { new: Cmd.new, os_str: OsStr.from_str, spawn!: Cmd.Command.spawn_leashed!, millis: Duration.millis },
        { timeout: TimeoutMilliseconds(5000) },
    )?
    clock = page.clock()
    clock.install_at!("2024-02-02T08:00:00Z")?
    clock.pause_at!("2024-02-02T10:00:00Z")?
    page.navigate!(Url.to_str(Url.append_path(url, ["route-test"]).ok_or(url)))?

    # The page fetches half a second after the click. The clock is paused,
    # so the timer fires when the test runs the clock. The request it sends
    # meets the block's rule and is held.
    page.with_routes!(hold, |routed| {
        routed.find("#fetch-later").click!()?
        assert!(routed.find("#result").has_text("Waiting")) ? |e| TimerShouldNotFireWhilePaused(Str.inspect(e))
        routed.clock().run_for!(Duration.millis(500))?
        assert!(routed.find("#result").has_text("Fetching")) ? |e| TimerRequestShouldBeHeld(Str.inspect(e))
        released = routed.release!(Fulfill({ status: 418, headers: [], body: Str.to_utf8("held on a timer") }))?
        if released != 1 { Err(ReleaseShouldAnswerTheTimerRequest(released))? } else { {} }
        assert!(routed.find("#result").has_text("418 held on a timer")) ? |e| ReleaseShouldAnswerTheHeldRequest(Str.inspect(e))
        Ok({})
    })?

    # release! waits for a request on the browser's real time, not on the
    # page's paused one: with nothing held it gives up at the timeout.
    page.with_routes!(hold, |routed| {
        match routed.release!(Continue) {
            Err(NoHeldRequest) => Ok({})
            Ok(_) => Err(ReleaseWithNothingHeldShouldFail)
            Err(other) => Err(other)
        }
    })?

    # And it sees a request that is held only after it started waiting:
    # this one fires when the server answers another, 300 ms after the click.
    page.with_routes!(hold, |routed| {
        routed.find("#fetch-after-reply").click!()?
        released = routed.release!(Fulfill({ status: 418, headers: [], body: Str.to_utf8("held late") }))?
        if released != 1 { Err(ReleaseShouldWaitForTheLateRequest(released))? } else { {} }
        assert!(routed.find("#result").has_text("418 held late")) ? |e| ReleaseShouldAnswerTheLateRequest(Str.inspect(e))
        Ok({})
    })?

    browser.close!()
}
