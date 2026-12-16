app [main!] {
    pf: platform "https://github.com/niclas-ahden/basic-cli/releases/download/0.32.0/3MnQnCrtfe6XS5qx58MnAGU6iWk8i1N24MYfoejcWeax.tar.zst",
    playwright: "../../package/main.roc",
    url: "https://github.com/niclas-ahden/roc-url/releases/download/0.7.1/AuBv5v9TGGUS4yRtC8tLEVyEr7MkaReZCeuu2sYANn8F.tar.zst",
    spec: "https://github.com/niclas-ahden/roc-spec/releases/download/0.7.1/GXr8UJ7VDaJ8HYykmVYtTjLs7X4bZeE9YDTzAHoVXFJ9.tar.zst",
}

import pf.Cmd
import pf.Duration
import pf.Env
import pf.OsStr
import pf.Utc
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

## install! starts the fake clock at the current time, so the page's `Date`
## is the real one until the test moves it, and the page's timers fire when
## the test says so.
main! : List(OsStr) => Try({}, _)
main! = |_args| {
    url = worker_url!({})
    { browser, page } = Playwright.launch_page_with!(
        { new: Cmd.new, os_str: OsStr.from_str, spawn!: Cmd.Command.spawn_leashed!, millis: Duration.millis },
        { timeout: TimeoutMilliseconds(5000) },
    )?
    clock = page.clock()
    clock.install!()?
    page.navigate!(Url.to_str(Url.append_path(url, ["clock-test"]).ok_or(url)))?

    # Twenty days in one step, which only a fake clock can take. The page's
    # 5 s timeout has fired by the time the call returns, since the clock
    # was there before the page set it. The text is read once. Waiting for
    # it would prove nothing, since a real timeout fires within five
    # seconds too.
    twenty_days = Duration.seconds(20 * 24 * 60 * 60)
    clock.fast_forward!(twenty_days)?
    Assert.eq(page.text_content!("#timeout")?, "fired") ? |e| TimeoutShouldHaveFired(e)

    # The page then says twenty days from now, give or take the time this
    # test has been running.
    page_now = page.evaluate!("String(Date.now())")?
    page_millis =
        match I128.from_str(page_now) {
            Ok(millis) => millis
            Err(_) => Err(PageTimeShouldBeANumber(page_now))?
        }
    ahead = page_millis - Utc.now!().to_millis_since_epoch()
    a_minute = 60 * 1000
    Assert.gt(ahead, twenty_days.to_millis().to_i128() - a_minute) ? |e| ClockStartedBeforeNow(e)
    Assert.lt(ahead, twenty_days.to_millis().to_i128() + a_minute) ? |e| ClockStartedAfterNow(e)

    browser.close!()
}
