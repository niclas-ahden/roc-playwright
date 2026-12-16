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

## select_option! picks options by value, by label, by either, or by index,
## each entry of the list its own way, fires `change` like a user's
## selection, and returns the values of the selected options. A multiple
## select takes every match, and an empty list deselects everything.
main! : List(OsStr) => Try({}, _)
main! = |_args| {
    url = worker_url!({})
    { browser, page } = Playwright.launch_page_with!(
        { new: Cmd.new, os_str: OsStr.from_str, spawn!: Cmd.Command.spawn_leashed!, millis: Duration.millis },
        { timeout: TimeoutMilliseconds(5000) },
    )?
    page.navigate!(Url.to_str(Url.append_path(url, ["select-test"]).ok_or(url)))?

    color = page.find("#color")
    Assert.eq(color.select_option!([Value("b")])?, ["b"]) ? |e| ByValue(e)
    Playwright.assert!(color.has_value("b"))?
    Playwright.assert!(page.find("#inputs").has_text("inputs: 1"))?
    Playwright.assert!(page.find("#changes").has_text("changes: 1"))?

    Assert.eq(color.select_option!([Label("Green")])?, ["g"]) ? |e| ByLabel(e)
    Assert.eq(color.select_option!([ValueOrLabel("Red")])?, ["r"]) ? |e| ByValueOrLabel(e)
    Assert.eq(color.select_option!([ValueOrLabel("g")])?, ["g"]) ? |e| ByValueOrLabelValue(e)
    Assert.eq(color.select_option!([Index(2)])?, ["b"]) ? |e| ByIndex(e)

    # The page-level function, like the other actions.
    Assert.eq(Playwright.select_option!(page, "#color", [Value("r")])?, ["r"]) ? |e| PageLevel(e)

    toppings = page.find("#toppings")
    Assert.eq(toppings.select_option!([Index(0), Index(2)])?, ["ham", "cheese"]) ? |e| Multiple(e)
    # One call can match each option its own way. The values come back in
    # the order of the page, not of the list.
    Assert.eq(toppings.select_option!([Label("Cheese"), Value("ham")])?, ["ham", "cheese"]) ? |e| MixedKinds(e)
    Assert.eq(toppings.select_option!([ValueOrLabel("Olives"), Index(2), Value("ham")])?, ["ham", "olives", "cheese"]) ? |e| ThreeKinds(e)
    # A multiple select fails when an entry matches no option, and keeps
    # its selection.
    _ = Assert.err(toppings.select_option!([Value("ham"), Label("Pineapple")])) ? |e| OneEntryWithoutAnOption(e)
    Assert.eq(toppings.select_option!([Index(1)])?, ["olives"]) ? |e| ReplacesTheSelection(e)
    Assert.eq(toppings.select_option!([])?, []) ? |e| DeselectAll(e)

    # An option that is not there fails within the timeout instead of
    # selecting nothing, and what was selected stays selected.
    _ = Assert.err(color.select_option!([Value("purple")])) ? |e| NoSuchOption(e)
    Playwright.assert!(color.has_value("r"))?

    # The element method takes one element and says so when the selector
    # matches several. The page-level function takes the first.
    match page.find("select").select_option!([Value("g")]) {
        Err(SelectOptionError(message)) => Assert.contains(message, "strict mode violation") ? |e| StrictMessage(e)
        _ => Err(SeveralSelectsShouldFailTheElementMethod)?
    }
    Playwright.assert!(color.has_value("r"))?
    Assert.eq(Playwright.select_option!(page, "select", [Value("g")])?, ["g"]) ? |e| PageLevelTakesTheFirst(e)
    Playwright.assert!(color.has_value("g"))?

    # A select the page keeps out of sight is not selected, and keeps its
    # value. With `force`, the element method and the page-level function
    # both select it.
    hidden = page.find("#hidden")
    Playwright.assert!(hidden.is_hidden())?
    _ = Assert.err(hidden.select_option!([Label("Large")])) ? |e| HiddenShouldFail(e)
    Playwright.assert!(hidden.has_value("s"))?
    Assert.eq(hidden.select_option_with!([Label("Large")], { force: Bool.True })?, ["l"]) ? |e| HiddenForced(e)
    Playwright.assert!(hidden.has_value("l"))?
    Assert.eq(page.select_option_with!("#hidden", [Value("m")], { force: Bool.True })?, ["m"]) ? |e| HiddenForcedPageLevel(e)
    Playwright.assert!(hidden.has_value("m"))?

    # The same goes for a disabled select.
    disabled = page.find("#disabled")
    _ = Assert.err(disabled.select_option!([Value("no")])) ? |e| DisabledShouldFail(e)
    Playwright.assert!(disabled.has_value("yes"))?
    Assert.eq(disabled.select_option_with!([Value("no")], { force: Bool.True })?, ["no"]) ? |e| DisabledForced(e)

    # Without `force` in the options, select_option_with! waits like
    # select_option!: this select is enabled a moment after the click.
    page.find("#enable-late").click!()?
    Assert.eq(page.find("#late").select_option_with!([Value("two")], {})?, ["two"]) ? |e| EnabledLater(e)

    browser.close!()
}
