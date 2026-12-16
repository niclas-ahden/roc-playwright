## A Roc library for browser automation, powered by [Playwright](https://playwright.dev/).
##
## ```
## { browser, page } = Playwright.launch_page!({ new: Cmd.new, os_str: OsStr.from_str, spawn!: Cmd.Command.spawn_leashed!, millis: Duration.millis }, Chromium(DefaultChannel))?
## Playwright.navigate!(page, "https://example.com")?
## title = Playwright.get_title!(page)?
## browser.close!()
## ```
##
## The [PlatformHooks] record wires the package to the host platform's process-spawning
## API, here [`niclas-ahden/basic-cli`](https://www.github.com/niclas-ahden/basic-cli)'s own functions, passed as they are. Everything after launch goes
## through the [Browser] and [Page] values it returns.
import base64.Base64

Playwright :: [].{

	## The host platform's process-spawning API, wired in at launch. Roc has no
	## parameterized modules, so the entry points arrive as plain function
	## values, [`niclas-ahden/basic-cli`](https://www.github.com/niclas-ahden/basic-cli)'s own, passed as they are:
	##
	## ```
	## { new: Cmd.new, os_str: OsStr.from_str, spawn!: Cmd.Command.spawn_leashed!, millis: Duration.millis }
	## ```
	##
	## `new`, `os_str` and `millis` are here because they build values only
	## the platform can make: a command, the `OsStr` its program and arguments
	## are, and the `Duration` a pipe read or write waits for. `spawn!` is a
	## genuine choice. `Cmd.Command.spawn_leashed!` takes the driver and its
	## browsers down with the program however it dies, Ctrl+C and crashes
	## included, so a cancelled test run leaves no browser behind. Pass
	## `Cmd.Command.spawn!` on a platform without it. Everything past that is
	## reached through methods on the platform's own types: the command's
	## `args`, `stdin`, `stdout` and `pending_limit`, and the child's
	## `write_bytes!`, `read!` and `close!`, which basic-cli's `Cmd.Command`
	## and `Cmd.Child` carry under exactly those names.
	##
	## `driver` names the Playwright CLI to spawn, and defaults to `playwright`
	## — what an install puts on PATH. Set it only when yours lives somewhere a
	## PATH lookup will not find it. It belongs here rather than in
	## [LaunchOptions] because it describes the installation, not the browser
	## session: every launch in a program goes through one Playwright, so a
	## per-launch setting could only ever drift between two launches that meant
	## to share it.
	##
	## `driver_output_buffer_bytes` is how many bytes of the driver's output may
	## wait unread before the platform gives up on the driver (basic-cli's
	## `Cmd.pending_limit`). It defaults to 64 MiB. One driver message can carry
	## a whole request body, base64 encoded, so the default lets a page post
	## about 48 MiB at once. Raise it if your tests send more, or the driver
	## dies with its stdout closed.
	##
	## Because those two fields carry defaults, a hooks record written inline at
	## the call, as the examples here and in the tests do, may leave them out.
	## A record bound to a name first is a committed argument by then, and has
	## to either spell the fields or carry a `PlatformHooks` annotation, for
	## basic-cli `Playwright.PlatformHooks(OsStr, Cmd.Command, Cmd.Child, [CmdErr(Cmd.Err), Interrupted], Duration)`.
	##
	## `os_str`, `cmd`, `child` and `duration` are whatever the platform's
	## native string, command, child-process and duration types are. `err` is
	## its spawn error type. All stay generic so the package does not depend
	## on any one platform.
	##
	## The driver is spawned with its stdin and stdout piped, which the package
	## asks for itself: the wire protocol needs both, so it is not the caller's
	## choice. A read hands back one chunk of whatever has arrived, so the
	## package reassembles chunks until it holds the whole message.
	PlatformHooks(os_str, cmd, child, err, duration) := {
		new : os_str -> cmd,
		os_str : Str -> os_str,
		spawn! : cmd => Try(child, err),
		millis : U64 -> duration,
		driver : Str ?? "playwright",
		# 64 MiB. Written out, since `64 * 1024 * 1024` here crashes Roc c5261f3
		# and the nightlies of that time (fine on 058280a).
		driver_output_buffer_bytes : U64 ?? 67_108_864,
	}

	## A running browser, returned by [launch!]. The three closures are built
	## once at launch with the spawned driver process bound inside, so every
	## call downstream is unary. `read_chunk!` returns the next chunk of the
	## driver's output, however much has arrived. `err` is the platform's I/O
	## error type.
	Browser(err) : PlaywrightBrowser(err)

	## A browser context with isolated session state (cookies, storage,
	## permissions). Returned by [new_context!].
	Context(err) : PlaywrightContext(err)

	## A page (browser tab), where automation happens. Returned by [new_page!]
	## or [launch_page!]. Almost every function in this module takes one.
	Page(err) : PlaywrightPage(err)

	## The fake clock of a page's browser context: Playwright's `page.clock`.
	## Returned by [Page.clock]. Every page of the context shares it.
	Clock(err) : PlaywrightClock(err)

	## A page's `localStorage` or `sessionStorage` for the origin it shows:
	## Playwright's `page.localStorage` and `page.sessionStorage`. Returned by
	## [Page.local_storage] and [Page.session_storage].
	##
	## The blank page a browser starts on has no storage, and every call on
	## it is a `WebStorageError`. Navigate first.
	WebStorage(err) : PlaywrightWebStorage(err)

	## Which of a selector's matches an [Element] refers to. `Only` is what
	## [Page.find] produces. `Nth` comes from [Elements.nth] and friends.
	Which : [Only, Nth(I64)]

	## A single element: a page plus the selector that finds it, resolved fresh
	## on every call rather than held as a handle. Produced by [Page.find].
	Element(err) : PlaywrightElement(err)

	## Zero or more elements. Deliberately has no actions: there is no sensible
	## meaning for clicking or filling a set. Produced by [Page.find_all].
	Elements(err) : PlaywrightElements(err)

	## Ways [launch!] and [launch_with!] can fail. `CouldNotStartDriver` means the
	## driver process would not start, and carries why plus what to do about it;
	## it is deliberately not named for one cause, since a missing binary and an
	## unrunnable one both land here. `DriverIoFailed` is a read from or a write
	## to the driver's pipe that failed, and carries the platform's error as
	## text.
	## `BrowserLaunchFailed` carries the driver's error message.
	## `UnsupportedDriver` means the Playwright on PATH is older than 1.64, the
	## first whose wire protocol this package speaks, and carries the driver's
	## complaint. Upgrade Playwright, or point `driver` at a newer one.
	LaunchError(e) : [
		CouldNotStartDriver(Str),
		DriverIoFailed(Str),
		BrowserTypeNotFound(Str),
		BrowserLaunchFailed(Str),
		UnsupportedDriver(Str),
		..e,
	]

	## Ways [launch_page!] and [launch_page_with!] can fail: everything in
	## [LaunchError] plus the context and page creation steps.
	LaunchPageError(e) : [
		CouldNotStartDriver(Str),
		DriverIoFailed(Str),
		BrowserTypeNotFound(Str),
		BrowserLaunchFailed(Str),
		UnsupportedDriver(Str),
		NewContextError(Str),
		NewPageError(Str),
		..e,
	]

	## Options for [launch_with!]. Every field carries a default, so a call
	## spells only what it changes, e.g. `{ headless: Bool.False }`. Like
	## [PlatformHooks]'s `driver`, the defaults fill in a record written
	## inline at the call. A record bound to a name first has to spell every
	## field or carry a `LaunchOptions` annotation.
	LaunchOptions := {
		browser_type : BrowserType ?? Chromium(DefaultChannel),
		headless : Bool ?? Bool.True,
		timeout : Timeout ?? TimeoutMilliseconds(30000),
		args : List(Str) ?? [],
	}

	## Options for [launch_page_with!]: [LaunchOptions] plus the context
	## options from [ContextOptions]. Every field carries a default, applied
	## the way [LaunchOptions] describes.
	LaunchPageOptions := {
		browser_type : BrowserType ?? Chromium(DefaultChannel),
		headless : Bool ?? Bool.True,
		timeout : Timeout ?? TimeoutMilliseconds(30000),
		args : List(Str) ?? [],
		has_touch : Bool ?? Bool.False,
		permissions : List(Str) ?? [],
	}

	## Options for [new_context_with!]. Every field carries a default, applied
	## the way [LaunchOptions] describes.
	ContextOptions := {
		has_touch : Bool ?? Bool.False,
		permissions : List(Str) ?? [],
	}

	## Ways the driver-backed claims ([Element.has_text], [Elements.has_count],
	## [Page.has_title], ...) can fail when asserted. `AssertionFailed` carries
	## the human-readable explanation of an expectation that did not hold.
	## `ExpectError` carries a usage error the driver reported instead of
	## checking, like a strict mode violation or an invalid selector.
	## `UnexpectedExpectResponse` carries a response that did not decode.
	AssertError(e) : [
		AssertionFailed(Str),
		ExpectError(Str),
		UnexpectedExpectResponse(Str),
		..e,
	]

	## Error unions the client-side quantified claims work in. Each is the
	## union of the reads the claim performs (one per match, plus the count
	## read) plus `AssertionFailed`, which carries the human-readable
	## explanation.
	ValueAssertError(e) : [
		InputValueError(Str),
		InputValueNotFound,
		UnexpectedStringResponse(Str),
		QueryCountError(Str),
		QueryCountNoResult,
		UnexpectedIntResponse(Str),
		AssertionFailed(Str),
		..e,
	]

	AttrAssertError(e) : [
		AttributeNotFound,
		AttributeError(Str),
		DecodeError,
		QueryCountError(Str),
		QueryCountNoResult,
		UnexpectedIntResponse(Str),
		AssertionFailed(Str),
		..e,
	]

	## Options for [navigate_with!]. `wait_until` defaults to `Load`, applied
	## the way [LaunchOptions] describes, which makes an inline
	## `{ url }` mean the same as [navigate!].
	NavigateOptions := {
		url : Str,
		wait_until : WaitUntil ?? Load,
	}

	## Start and end point of a touch gesture, in CSS pixels relative to the
	## viewport. Used by [touch_scroll!], [touch_swipe!] and [touch_drag!].
	Gesture : {
		start_x : F64,
		start_y : F64,
		end_x : F64,
		end_y : F64,
	}

	## A virtual WebAuthn authenticator on a page, from [add_virtual_authenticator!].
	VirtualAuthenticator(err) := {
		page : Page(err),
		session_guid : Str,
		authenticator_id : Str,
	}.{
		credentials! = |authenticator| Playwright.virtual_credentials!(authenticator)
		remove! = |authenticator| Playwright.remove_virtual_authenticator!(authenticator)
	}

	## A passkey a virtual authenticator holds. The id and the user handle are
	## base64, as CDP gives them. `rp_id` and `user_handle` are empty when CDP
	## leaves them out.
	VirtualCredential : {
		credential_id : Str,
		rp_id : Str,
		user_handle : Str,
		is_resident : Bool,
		sign_count : U32,
	}

	## Which browser engine to use. `Chromium` carries the [Channel] picking
	## which Chromium distribution to launch, e.g. `Chromium(DefaultChannel)`.
	## Firefox and WebKit are always Playwright's bundled builds, so they take
	## no channel.
	BrowserType : [Chromium(Channel), Firefox, WebKit]

	## Which Chromium distribution to launch.
	##
	## `DefaultChannel` is Playwright's default. Since Playwright 1.49 that is a
	## stripped "headless shell" build with no media-capture support when
	## headless.
	##
	## `Full` is the full Playwright-bundled Chromium build (the `"chromium"`
	## channel). Use it when a headless test needs media APIs like `getUserMedia`.
	##
	## `Chrome` and `MsEdge` are the branded stable browsers. They ship the
	## proprietary media codecs (H.264, AAC) that the bundled builds lack. They
	## require Chrome or Edge to be installed on the machine.
	##
	## `Custom` passes any other Playwright channel name, e.g.
	## `Custom("chrome-beta")` or `Custom("msedge-dev")`.
	Channel : [DefaultChannel, Full, Chrome, MsEdge, Custom(Str)]

	## Timeout for action and navigation operations (click, fill, navigate, etc.)
	## and for how long the expect-based assertions keep re-checking before
	## failing. Does not affect browser launch, which always uses a 30s timeout.
	## `NoTimeout` means wait indefinitely.
	Timeout : [TimeoutMilliseconds(U64), NoTimeout]

	## When to consider navigation complete.
	WaitUntil : [Load, DomContentLoaded, NetworkIdle, Commit]

	## State to wait for with [wait_for!].
	WaitForState : [Visible, Hidden, Attached, Detached]

	## Keyboard key for press, up, and down operations.
	Key : [
		# Navigation
		Escape,
		Enter,
		Tab,
		Backspace,
		Delete,
		Insert,
		Space,
		# Arrows
		ArrowUp,
		ArrowDown,
		ArrowLeft,
		ArrowRight,
		# Page navigation
		Home,
		End,
		PageUp,
		PageDown,
		# Function keys
		F1,
		F2,
		F3,
		F4,
		F5,
		F6,
		F7,
		F8,
		F9,
		F10,
		F11,
		F12,
		# Modifiers
		Shift,
		Control,
		Alt,
		Meta,
		ControlOrMeta,
		# Letters
		KeyA,
		KeyB,
		KeyC,
		KeyD,
		KeyE,
		KeyF,
		KeyG,
		KeyH,
		KeyI,
		KeyJ,
		KeyK,
		KeyL,
		KeyM,
		KeyN,
		KeyO,
		KeyP,
		KeyQ,
		KeyR,
		KeyS,
		KeyT,
		KeyU,
		KeyV,
		KeyW,
		KeyX,
		KeyY,
		KeyZ,
		# Digits
		Digit0,
		Digit1,
		Digit2,
		Digit3,
		Digit4,
		Digit5,
		Digit6,
		Digit7,
		Digit8,
		Digit9,
		# Punctuation
		Backquote,
		Minus,
		Equal,
		BracketLeft,
		BracketRight,
		Backslash,
		Semicolon,
		Quote,
		Comma,
		Period,
		Slash,
	]

	## Modifier keys for [key_press!] and [key_press_targetless!] combinations.
	## `ControlOrMeta` resolves to `Meta` on macOS and `Control` on Linux/Windows.
	Modifier : [Control, Shift, Alt, Meta, ControlOrMeta]

	## Bounding box of an element in CSS pixels, relative to the main frame viewport.
	BoundingBox : {
		x : F64,
		y : F64,
		width : F64,
		height : F64,
	}

	## What to set on a file input. Either file paths or in-memory buffers.
	InputFiles : [Paths(List(Str)), Buffers(List(FilePayload))]

	## A file to upload from memory (no disk file needed).
	FilePayload : {
		name : Str,
		mime_type : Str,
		buffer : List(U8),
	}

	# TODO: Let a string literal be a `ValueOrLabel` in an [OptionMatch], as
	# a plain string is in Playwright, by giving the type a `from_quote`,
	# once we know if https://github.com/roc-lang/roc/issues/13959 is an
	# intentional design or a bug.

	## One option for [select_option!] to select in a `<select>`, matched by
	## its `value` attribute, its label (the text the user sees), either of
	## the two (what Playwright does with a plain string), or its position
	## from 0. One list can hold several kinds:
	## `[Value("ham"), Label("Cheese")]`.
	##
	## A `<select multiple>` gets every match, and fails if an entry matches
	## no option. A single select gets one option, the first on the page that
	## any entry matches, and the other entries are not looked at. An empty
	## list deselects everything.
	OptionMatch : [Value(Str), Label(Str), ValueOrLabel(Str), Index(U64)]

	## A point in time for [Clock]. Write it as a string literal holding an
	## ISO 8601 date, or date and time: `"2024-02-02"`, `"2024-02-02T08:00"`,
	## `"2024-02-02T08:00:00Z"` or `"2024-02-02T08:00:00.000+01:00"`. A
	## literal that is not such a time, or names a day that does not exist,
	## is a compile error. A date and time without `Z` or an offset is local
	## time on the machine. A date alone is midnight UTC.
	##
	## A time worked out while the program runs is an `EpochMillis`, the
	## milliseconds since 1970-01-01T00:00:00Z that JavaScript's `Date.now()`
	## counts, or a `DateString`, any string that JavaScript's `Date` parses.
	## The driver reads those, so one it cannot read is a `ClockError`.
	ClockTime := [EpochMillis(I64), DateString(Str)].{
		from_quote : Str -> Try(ClockTime, [BadQuotedBytes(Str)])
		from_quote = |text|
			match check_clock_time(text) {
				Ok({}) => Ok(DateString(text))
				Err(problem) => Err(BadQuotedBytes(problem))
			}
	}

	## Options for [select_option_with!]. `force` defaults to `Bool.False`,
	## applied the way [LaunchOptions] describes. With `force` set, the
	## option is selected without waiting for the element to be visible and
	## enabled, like Playwright's `force`. It is how to select in a native
	## `<select>` that a custom dropdown keeps hidden. A disabled select is
	## then changed too.
	SelectOptions := {
		force : Bool ?? Bool.False,
	}

	## One entry of a [WebStorage].
	StorageItem : {
		name : Str,
		value : Str,
	}

	## How a routed request is answered (see [with_routes!]): one of the
	## answers in [RouteAnswer], given right away, or `Hold`, which keeps the
	## request pending until [release!] gives the answer.
	RouteAction : [
		## Answer with this response yourself. The request never leaves the
		## browser, so the server never sees it. The body is bytes, so it can
		## be anything: `Str.to_utf8("...")` for text, or an image, or nothing.
		Fulfill({ status : U16, headers : List({ name : Str, value : Str }), body : List(U8) }),
		## Fail the request without a response, the way the network would.
		## `fetch` rejects and a navigation lands on the browser's error page.
		## The [AbortReason] is what the browser reports as the cause. `Failed`
		## is the generic one.
		Abort(AbortReason),
		## Let the request reach the network as if no rule matched. As a
		## rule's action it carves an exception out of a wider rule listed
		## after it. As the answer to [release!] it lets a held request go on
		## to the server.
		Continue,
		## Keep the request pending in the browser, so the page stays in
		## whatever state it shows while the request is in flight, until
		## [release!] answers it. Leaving the [with_routes!] block that holds
		## it lets it through as `Continue`. Meant for fetches the page makes:
		## a held navigation leaves the page with nothing to show.
		Hold,
	]

	## The answers [release!] can give a held request: the [RouteAction]s
	## that answer right away.
	RouteAnswer : [
		Fulfill({ status : U16, headers : List({ name : Str, value : Str }), body : List(U8) }),
		Abort(AbortReason),
		Continue,
	]

	## Why an `Abort` failed, as the browser reports it. Chromium tells them
	## apart (a `TimedOut` shows up as `net::ERR_TIMED_OUT`, for example).
	## Firefox and WebKit report most of them as a generic failure. A page
	## cannot usually tell the difference from `fetch`, which rejects the same
	## way for all of them, so use `Failed` unless a test reads the browser's
	## error page.
	AbortReason : [
		Failed,
		Aborted,
		AccessDenied,
		AddressUnreachable,
		BlockedByClient,
		BlockedByResponse,
		ConnectionAborted,
		ConnectionClosed,
		ConnectionFailed,
		ConnectionRefused,
		ConnectionReset,
		InternetDisconnected,
		NameNotResolved,
		TimedOut,
	]

	## The HTTP methods a [RouteRule] applies to: one of them, or any.
	RouteMethod : [AnyMethod, GET, HEAD, POST, PUT, PATCH, DELETE, OPTIONS]

	## One rule for [with_routes!]: requests whose URL matches `pattern` (a
	## URL glob, see there) and whose method is `method` get `action`. A rule
	## with `AnyMethod` applies to every method, so a REST resource can be
	## broken for writes while its reads still reach the server:
	##
	## ```
	## { pattern: "**/todos", method: POST, action: Abort(Failed) }
	## ```
	RouteRule : { pattern : Str, method : RouteMethod, action : RouteAction }

	## Launch a browser with default settings (headless, 30s timeout).
	##
	## ```
	## browser = Playwright.launch!(hooks, Chromium(DefaultChannel))?
	## ```
	launch! : PlatformHooks(_, _, _, _, _), BrowserType => Try(Browser(LaunchError(e)), LaunchError(e))
	launch! = |hooks, browser_type|
		Playwright.launch_with!(hooks, { browser_type, })

	## Launch a browser with custom options.
	##
	## `args` are extra command-line flags passed to the browser binary, e.g.
	## Chromium's `--use-fake-device-for-media-capture`. Pass `[]` for none.
	##
	## The Chromium distribution is picked by the [Channel] inside `browser_type`,
	## e.g. `Chromium(Full)` when a headless test needs media APIs like
	## `getUserMedia`.
	##
	## ```
	## browser = Playwright.launch_with!(hooks, {
	##     browser_type: Chromium(Full),
	##     headless: Bool.True,
	##     timeout: TimeoutMilliseconds(60000),
	##     args: ["--use-fake-device-for-media-capture"],
	## })?
	## ```
	launch_with! : PlatformHooks(_, _, _, _, _), LaunchOptions => Try(Browser(LaunchError(e)), LaunchError(e))
	launch_with! = |hooks, { browser_type, headless, timeout, args }| {
		# Bind the hooks to locals for reuse below. (Direct field calls on a
		# plain record parameter resolve as method dispatch, so they would
		# need parens anyway: `(hooks.new)(...)`.)
		new = hooks.new
		os_str = hooks.os_str
		spawn! = hooks.spawn!
		millis = hooks.millis
		driver = hooks.driver
		output_buffer_bytes = hooks.driver_output_buffer_bytes

		# The wire protocol needs both pipes, so the package asks for them.
		command = |program, arguments| new(os_str(program)).args(arguments.map(os_str)).stdin(Pipe).stdout(Pipe).pending_limit(output_buffer_bytes)

		spawn_driver! = |name| spawn!(command(name, ["run-driver"]))

		# On Unix the driver runs as the child of a shell, so the platform's
		# kill at program exit hits the shell and the driver is left to close
		# its browsers. Windows has no /bin/sh and falls through below.
		spawn_behind_sh! = |name|
			spawn!(command("/bin/sh", ["-c", driver_behind_sh, name, "run-driver"]))

		pipe_wait = millis(pipe_timeout_ms)

		# npm installs the CLI as `<name>.cmd` on Windows and never as an
		# `.exe`, while a spawn's PATH search there only ever appends `.exe`. So
		# a bare name resolves on Unix and nowhere else. Try the shim second
		# rather than ask the caller which system it is on: on Unix the first
		# spawn succeeds and this costs nothing.
		shim = "${driver}.cmd"

		# Behind the shell first. If that cannot spawn, or the driver never
		# answers from there, start it directly rather than fail on a shell
		# that will not run it.
		for route in [BehindSh, Direct] {
			spawned =
				match route {
					BehindSh => spawn_behind_sh!(driver).map_err(|_| NextRoute)
					Direct =>
						match spawn_driver!(driver) {
							Ok(c) => Ok(c)
							Err(why) =>
								match spawn_driver!(shim) {
									Ok(c) => Ok(c)

									# Report why the FIRST attempt failed, not the
									# shim's. Off Windows the shim was never going
									# to exist, so its NotFound would bury the real
									# cause. And the cause is the whole message:
									# `NotFound` means install it or point `driver`
									# at it, while `PermissionDenied` means it is
									# already there and telling someone to install
									# it sends them after the wrong thing.
									Err(_) =>
										Err(
											GiveUp(
												\\Could not spawn '${driver}': ${Str.inspect(why)}
												\\
												\\If it is not installed: `npm install -g playwright`, or add
												\\'pkgs.playwright-test' to your Nix devShell. If it is installed
												\\somewhere a PATH lookup will not find: set `driver` on the hooks
												\\record you pass to launch.
												\\
												\\('${shim}', the name npm installs on Windows, failed too.)
												,
											),
										)
								}
						}
				}

			match spawned {
				Err(NextRoute) => {}
				Err(GiveUp(message)) => { return Err(CouldNotStartDriver(message)) }
				Ok(child) => {
					# Bind the child into per-browser closures once. Everything
					# downstream (initialization and the cleanup on failure)
					# goes through these.
					write_stdin! = |bytes| child.write_bytes!(bytes, pipe_wait).map_err(|e| DriverIoFailed(Str.inspect(e)))
					# The next chunk of the driver's output, however much has
					# arrived. Its stderr is not part of the protocol.
					read_chunk! = |{}| {
						var $chunk = []
						while $chunk.is_empty() {
							match child.read!(pipe_wait) {
								Ok(Stdout(bytes)) => { $chunk = bytes }
								Ok(Stderr(_)) => {}
								Err(EndOfInput) => { return Err(DriverIoFailed(driver_gone)) }
								Err(e) => { return Err(DriverIoFailed(Str.inspect(e))) }
							}
						}
						Ok($chunk)
					}
					close_child! = |{}| child.close!().map_err(|e| DriverIoFailed(Str.inspect(e)))

					# Initialization is wrapped to ensure cleanup on failure.
					match initialize_browser!(write_stdin!, read_chunk!, close_child!, browser_type, headless, timeout, args) {
						Ok(browser) => { return Ok(browser) }
						Err(err) => {
							# Close the driver before returning the error
							_ = close_child!({})
							no_answer =
								match err {
									DriverIoFailed(msg) => msg == driver_gone
									_ => Bool.False
								}
							if !(no_answer and route == BehindSh) {
								return Err(err)
							}
						}
					}
				}
			}
		}

		# Not reached: the direct route always returns.
		Err(DriverIoFailed(driver_gone))
	}

	## Launch a browser and create a page in one step.
	##
	## ```
	## { browser, page } = Playwright.launch_page!(hooks, Chromium(DefaultChannel))?
	## ```
	launch_page! : PlatformHooks(_, _, _, _, _), BrowserType => Try({ browser : Browser(LaunchPageError(e)), page : Page(LaunchPageError(e)) }, LaunchPageError(e))
	launch_page! = |hooks, browser_type|
		Playwright.launch_page_with!(hooks, { browser_type, })

	## Launch a browser with custom options and create a page.
	##
	## Takes the same options as [launch_with!] plus the context options
	## `has_touch` and `permissions`, which are forwarded to [new_context_with!].
	##
	## ```
	## { browser, page } = Playwright.launch_page_with!(hooks, {
	##     headless: Bool.False,
	##     timeout: TimeoutMilliseconds(5000),
	## })?
	## ```
	##
	## Fields left out take the defaults [LaunchPageOptions] declares.
	launch_page_with! : PlatformHooks(_, _, _, _, _), LaunchPageOptions => Try({ browser : Browser(LaunchPageError(e)), page : Page(LaunchPageError(e)) }, LaunchPageError(e))
	launch_page_with! = |hooks, { browser_type, headless, timeout, args, has_touch, permissions }| {
		browser = Playwright.launch_with!(hooks, { browser_type, headless, timeout, args })?
		context = browser.new_context_with!({ has_touch, permissions })?
		page = context.new_page!()?
		Ok({ browser, page })
	}

	## Create a new browser context with isolated session state.
	##
	## ```
	## context = browser.new_context!()?
	## ```
	new_context! : Browser([NewContextError(Str), ..e]) => Try(Context([NewContextError(Str), ..e]), [NewContextError(Str), ..e])
	new_context! = |browser|
		browser.new_context_with!({ has_touch: Bool.False, permissions: [] })

	## Create a new browser context with options.
	##
	## `permissions` grants browser permissions to the context, e.g.
	## `["microphone"]` lets `getUserMedia` resolve without a prompt.
	##
	## ```
	## context = browser.new_context_with!({ has_touch: Bool.True })?
	## ```
	new_context_with! : Browser([NewContextError(Str), ..e]), ContextOptions => Try(Context([NewContextError(Str), ..e]), [NewContextError(Str), ..e])
	new_context_with! = |browser, { has_touch, permissions }| {
		write_child! = browser.write_stdin!
		read_chunk! = browser.read_chunk!

		context_params : NewContextParams
		context_params = { hasTouch: has_touch, permissions }
		context_msg = encode_request(msg_id, browser.browser_guid, "newContext", context_params, NoDeadline)
		send_message!(write_child!, context_msg)?

		{ guid: context_guid, rest } = read_until_create_guid!(read_chunk!, "BrowserContext", [])?
		response = read_until_response!({ ..browser_link(browser), pending: rest }, msg_id)?

		match response.error {
			Ok(err) => Err(NewContextError(err.error.message))
			Err(_) => Ok(Context.{ browser, context_guid, has_touch })
		}
	}

	## Create a new page (tab) in the browser context.
	##
	## ```
	## page = context.new_page!()?
	## ```
	new_page! : Context([NewPageError(Str), ..e]) => Try(Page([NewPageError(Str), ..e]), [NewPageError(Str), ..e])
	new_page! = |context| {
		browser = context.browser
		write_child! = browser.write_stdin!
		read_chunk! = browser.read_chunk!
		page_msg = encode_request(msg_id, context.context_guid, "newPage", {}, NoDeadline)
		send_message!(write_child!, page_msg)?

		{ page_guid, frame_guid, rest } = read_until_page_and_frame!(read_chunk!)?
		response = read_until_response!({ ..browser_link(browser), pending: rest }, msg_id)?

		match response.error {
			Ok(err) => Err(NewPageError(err.error.message))
			Err(_) => Ok(Page.{ context, page_guid, frame_guid, routes: [] })
		}
	}

	## Answer requests from the page yourself instead of letting them reach
	## the network, for as long as `body!` runs. Each [RouteRule] pairs a
	## URL pattern and a [RouteMethod] with a [RouteAction]: a `Fulfill`
	## response the server never sees, an `Abort` that fails the request
	## the way the network would, a `Continue` that lets it through, or a
	## `Hold` that keeps it pending until [release!] answers it. Requests no
	## rule matches go through untouched.
	##
	## `body!` receives the page with the rules in force, and everything
	## inside the block must go through that page: the rules travel with
	## the value, so a command on the outer page would let a held request
	## through to the server. The same goes for what was taken from the
	## outer page before the block, an [Element], a [Clock] or a
	## [WebStorage]: take it from the block's page again
	## (`routed.clock()`). When `body!` returns, with Ok or with Err,
	## the rules are removed again and its result is handed back, so a page
	## never carries a stale rule and a test that fails halfway cannot
	## leave the network broken for what follows. Blocks nest: the inner
	## rules are tried first, and among those the first in the list that
	## matches decides.
	##
	## Patterns are Playwright's URL globs, matched against the whole URL:
	## `*` matches any run of characters except `/`, `**/` any number of
	## whole path segments, a trailing `**` anything at all, `{a,b}` either
	## of the options, `\` the next character literally, and everything
	## else (`?` included) stands for itself.
	##
	## Intercepted requests are answered while a command on the page waits
	## for its reply (a click, an assertion, an evaluate), which is when the
	## driver is being read. A request the page fires while nothing is in
	## flight waits for the next command, in a test the assertion that
	## follows. Commands on the browser itself ([new_page!], [close!])
	## answer nothing.
	##
	## ```
	## refused = Fulfill({ status: 500, headers: [], body: Str.to_utf8("database on fire") })
	## page.with_routes!([{ pattern: "**/todos", method: POST, action: refused }], |routed| {
	##     routed.find("#save").click!()?
	##     assert!(routed.find(".notice").has_text("Could not save"))
	## })?
	## ```
	##
	## A `Hold` rule is how a test looks at what the page shows while a
	## request is in flight, without racing the server: the request stays
	## pending, the assertion runs against the in-flight state, and
	## [release!] then answers it however the test wants. Any request still
	## held when the block ends is let through as `Continue`.
	##
	## ```
	## page.with_routes!([{ pattern: "**/todos", method: POST, action: Hold }], |routed| {
	##     routed.find("#save").click!()?
	##     assert!(routed.find("#save").is_disabled())?
	##     routed.release!(Fulfill({ status: 500, headers: [], body: Str.to_utf8("database on fire") }))?
	##     assert!(routed.find(".notice").has_text("Could not save"))
	## })?
	## ```
	with_routes! : Page([RouteError(Str), ..e]), List(RouteRule), (Page([RouteError(Str), ..e]) => Try(a, [RouteError(Str), ..e])) => Try(a, [RouteError(Str), ..e])
	with_routes! = |page, rules, body!| {
		routed = set_routes!(page, rules.concat(page.routes))?
		result = body!(routed)
		# The rules go first: from here on nothing new is held for this block,
		# so what let_through_held! then takes is all there will ever be.
		restored = set_routes!(page, page.routes)
		let_through =
			if rules.any(|rule| is_hold(rule.action)) {
				let_through_held!(page)
			} else {
				Ok({})
			}
		match result {
			Ok(value) => {
				let_through?
				restored.map_ok(|_| value)
			}

			Err(e) => Err(e)
		}
	}

	## Answer every request a `Hold` rule of [with_routes!] is keeping
	## pending on this page, with one of the [RouteAnswer]s: a `Fulfill` the
	## server never sees, an `Abort`, or `Continue` to let it reach the
	## server after all. The page's `fetch` settles the way it would have,
	## and the next command sees the page as it is afterwards. Returns how
	## many requests were answered.
	##
	## The request need not be pending yet: a page fires many requests only
	## after an earlier one has answered (a chunk after its probe, a retry
	## after its back-off), so `release!` waits for one to be held, up to
	## the browser's timeout, and then answers every request held by then.
	## It does not wait for a second one, so the count is how many were held
	## at that moment and says nothing about requests the page fires later:
	## a test that counts them asserts on what the page shows once the last
	## one is out, and releases after that.
	##
	## Every held request on the page is answered, whichever [with_routes!]
	## block holds it. The end of a block is narrower: it lets through only
	## what its own rules held, so a request an outer block holds stays
	## pending through the blocks nested inside it.
	##
	## `NoHeldRequest` means none was pending by the timeout: the action that
	## should have fired the request did not, or no `Hold` rule matched it.
	## That is a failing test rather than a no-op, so it is an error.
	##
	## ```
	## _ = routed.release!(Continue)?
	## ```
	release! : Page([RouteError(Str), NoHeldRequest, ..e]), RouteAnswer => Try(U64, [RouteError(Str), NoHeldRequest, ..e])
	release! = |page, answer| {
		held = await_held!(page)?
		if held.is_empty() {
			Err(NoHeldRequest)
		} else {
			answer_all!(page.context.browser.write_stdin!, held, answer)?
			Ok(held.len())
		}
	}

	## Navigate to a URL.
	##
	## ```
	## Playwright.navigate!(page, "https://example.com")?
	## ```
	navigate! : Page([NavigateError(Str), ..e]), Str => Try({}, [NavigateError(Str), ..e])
	navigate! = |page, url| {
		goto_params : GotoParams
		goto_params = { url, }
		goto_msg = encode_request(msg_id, page.frame_guid, "goto", goto_params, page_deadline(page))
		exec_command!(page, goto_msg, |m| NavigateError(m))
	}

	## Go back one page in the page's history, like the browser's Back
	## button, and wait until the page it returns to has loaded: Playwright's
	## `page.goBack()`, within the browser's [Timeout]. With no page to go
	## back to, nothing happens. A new page starts at `about:blank`, which
	## counts as one.
	##
	## Use it rather than `history.back()` through [evaluate!], which
	## navigates behind Playwright's back and waits with no deadline. To
	## check where the page went, assert its URL, which waits for it:
	##
	## ```
	## page.go_back!()?
	## assert!(page.url_contains("/orders"))?
	## ```
	go_back! : Page([NavigateError(Str), ..e]) => Try({}, [NavigateError(Str), ..e])
	go_back! = |page| history_step!(page, "goBack")

	## Go forward one page in the page's history, like the browser's
	## Forward button, and wait until that page has loaded: Playwright's
	## `page.goForward()`, within the browser's [Timeout]. With no page to
	## go forward to, nothing happens.
	go_forward! : Page([NavigateError(Str), ..e]) => Try({}, [NavigateError(Str), ..e])
	go_forward! = |page| history_step!(page, "goForward")

	## Load the page again and wait until it has loaded: Playwright's
	## `page.reload()`, within the browser's [Timeout].
	reload! : Page([NavigateError(Str), ..e]) => Try({}, [NavigateError(Str), ..e])
	reload! = |page| history_step!(page, "reload")

	## Navigate to a URL with options.
	##
	## ```
	## Playwright.navigate_with!(page, { url: "https://example.com", wait_until: NetworkIdle })?
	## ```
	navigate_with! : Page([NavigateError(Str), ..e]), NavigateOptions => Try({}, [NavigateError(Str), ..e])
	navigate_with! = |page, { url, wait_until }| {
		goto_params : GotoWithWaitUntilParams
		goto_params = { url, waitUntil: wait_until_to_str(wait_until) }
		goto_msg = encode_request(msg_id, page.frame_guid, "goto", goto_params, page_deadline(page))
		exec_command!(page, goto_msg, |m| NavigateError(m))
	}

	## Get the page title.
	##
	## ```
	## title = Playwright.get_title!(page)?
	## ```
	get_title! : Page([TitleError(Str), TitleNotFound, UnexpectedStringResponse(Str), ..e]) => Try(Str, [TitleError(Str), TitleNotFound, UnexpectedStringResponse(Str), ..e])
	get_title! = |page| {
		title_msg = encode_request(msg_id, page.frame_guid, "title", {}, NoDeadline)
		exec_string_command!(page, title_msg, |m| TitleError(m), TitleNotFound)
	}

	## Get the text content of an element.
	##
	## ```
	## text = Playwright.text_content!(page, "h1")?
	## ```
	text_content! : Page([TextContentNotFound, TextContentError(Str), DecodeError, ..e]), Str => Try(Str, [TextContentNotFound, TextContentError(Str), DecodeError, ..e])
	text_content! = |page, selector| text_content_impl!(page, selector, Bool.False)

	## Get the value of an input or textarea.
	##
	## ```
	## value = Playwright.input_value!(page, "#email")?
	## ```
	input_value! : Page([InputValueError(Str), InputValueNotFound, UnexpectedStringResponse(Str), ..e]), Str => Try(Str, [InputValueError(Str), InputValueNotFound, UnexpectedStringResponse(Str), ..e])
	input_value! = |page, selector| input_value_impl!(page, selector, Bool.False)

	## Get an attribute value from an element.
	##
	## ```
	## href = Playwright.get_attribute!(page, "a.nav-link", "href")?
	## ```
	get_attribute! : Page([AttributeNotFound, AttributeError(Str), DecodeError, ..e]), Str, Str => Try(Str, [AttributeNotFound, AttributeError(Str), DecodeError, ..e])
	get_attribute! = |page, selector, attribute_name| get_attribute_impl!(page, selector, attribute_name, Bool.False)

	## Click an element.
	##
	## ```
	## Playwright.click!(page, "button#submit")?
	## ```
	click! : Page([ClickError(Str), ..e]), Str => Try({}, [ClickError(Str), ..e])
	click! = |page, selector| click_impl!(page, selector, Bool.False)

	## Check a checkbox or radio button. If already checked, this is a no-op.
	## Sets the checked state via JS and dispatches `input` + `change` events.
	##
	## Note: Chromium's CDP click does not fire `change` events on custom-styled
	## checkboxes (`appearance: none`), so we set the state and dispatch events
	## directly via JS instead.
	##
	## ```
	## Playwright.check!(page, "input[type='checkbox']")?
	## ```
	check! : Page([CheckError(Str), DecodeError, EvaluateReturnedNull, EvaluateError(Str), ..e]), Str => Try({}, [CheckError(Str), DecodeError, EvaluateReturnedNull, EvaluateError(Str), ..e])
	check! = |page, selector|
		Playwright.set_checked!(page, selector, Bool.True)

	## Uncheck a checkbox. If already unchecked, this is a no-op.
	## Sets the checked state via JS and dispatches `input` + `change` events.
	##
	## ```
	## Playwright.uncheck!(page, "input[type='checkbox']")?
	## ```
	uncheck! : Page([CheckError(Str), DecodeError, EvaluateReturnedNull, EvaluateError(Str), ..e]), Str => Try({}, [CheckError(Str), DecodeError, EvaluateReturnedNull, EvaluateError(Str), ..e])
	uncheck! = |page, selector|
		Playwright.set_checked!(page, selector, Bool.False)

	## Set a checkbox or radio button to `desired`. Backs [check!]/[uncheck!].
	##
	## ```
	## Playwright.set_checked!(page, "#terms", Bool.True)?
	## ```
	set_checked! : Page([CheckError(Str), DecodeError, EvaluateReturnedNull, EvaluateError(Str), ..e]), Str, Bool => Try({}, [CheckError(Str), DecodeError, EvaluateReturnedNull, EvaluateError(Str), ..e])
	set_checked! = |page, selector, desired| set_checked_impl!(page, selector, desired, Bool.False)

	## Set the value of an input or textarea directly, without individual key events.
	## Use [key_type!] if the app relies on keydown/keyup events.
	##
	## Remember that for client-side apps you'll need to [wait_for!] your app to
	## initialize and register event listeners before calling [fill!].
	##
	## ```
	## Playwright.fill!(page, "#email", "user@example.com")?
	## ```
	fill! : Page([FillError(Str), ..e]), Str, Str => Try({}, [FillError(Str), ..e])
	fill! = |page, selector, value| fill_impl!(page, selector, value, Bool.False)

	## Set files for a file input element. Accepts either file paths or in-memory buffers.
	##
	## ```
	## # From file paths
	## Playwright.set_input_files!(page, "#upload", Paths(["/tmp/test.zip"]))?
	##
	## # From in-memory buffers (no disk file needed)
	## Playwright.set_input_files!(page, "#upload", Buffers([{
	##     name: "test.zip",
	##     mime_type: "application/zip",
	##     buffer: List.repeat(0u8, 1024),
	## }]))?
	##
	## # Clear file input
	## Playwright.set_input_files!(page, "#upload", Paths([]))?
	## ```
	set_input_files! : Page([SetInputFilesError(Str), ..e]), Str, InputFiles => Try({}, [SetInputFilesError(Str), ..e])
	set_input_files! = |page, selector, input_files| {
		timeout = timeout_to_ms(page.context.browser.timeout)

		# Empty list for either variant means "clear the file input".
		# Playwright requires {payloads: []} for clearing (not {localPaths: []}).
		message_bytes =
			match input_files {
				Paths(paths) =>
					if paths.is_empty() {
						clear_params : { selector : Str, payloads : List({ name : Str, mimeType : Str, buffer : Str }) }
						clear_params = { selector, payloads: [] }
						clear_msg = encode_request(msg_id, page.frame_guid, "setInputFiles", clear_params, Within(timeout))
						clear_msg
					} else {
						paths_params : { selector : Str, localPaths : List(Str) }
						paths_params = { selector, localPaths: paths }
						paths_msg = encode_request(msg_id, page.frame_guid, "setInputFiles", paths_params, Within(timeout))
						paths_msg
					}

				Buffers(payloads) => {
					wire_payloads = payloads.map(
						|p| {
							name: p.name,
							mimeType: p.mime_type,
							buffer: Base64.encode(p.buffer),
						},
					)
					buffers_params : { selector : Str, payloads : List({ name : Str, mimeType : Str, buffer : Str }) }
					buffers_params = { selector, payloads: wire_payloads }
					buffers_msg = encode_request(msg_id, page.frame_guid, "setInputFiles", buffers_params, Within(timeout))
					buffers_msg
				}
			}

		exec_command!(page, message_bytes, |m| SetInputFilesError(m))
	}

	## Select options in a `<select>` element, waiting for it to be visible
	## and enabled, and dispatch `input` and `change` events as a user's
	## selection does: Playwright's `selectOption`, within the browser's
	## [Timeout]. Each entry of the list is an [OptionMatch], which says how
	## to find one option. Returns the values of the selected options.
	##
	## If no option matches before the timeout, it fails with
	## `SelectOptionError` and the selection stays as it was. See
	## [select_option_with!] for a select that is hidden.
	##
	## ```
	## _ = Playwright.select_option!(page, "#color", [Value("blue")])?
	## _ = Playwright.select_option!(page, "#color", [Label("Blue")])?
	## selected = Playwright.select_option!(page, "#toppings", [Label("Ham"), Index(2)])?
	## ```
	select_option! : Page([SelectOptionError(Str), ..e]), Str, List(OptionMatch) => Try(List(Str), [SelectOptionError(Str), ..e])
	select_option! = |page, selector, options| select_option_impl!(page, selector, options, Bool.False, Bool.False)

	## [select_option!], with options: `force` to select in an element that
	## is hidden or disabled.
	##
	## ```
	## _ = Playwright.select_option_with!(page, "#size", [Value("l")], { force: Bool.True })?
	## ```
	select_option_with! : Page([SelectOptionError(Str), ..e]), Str, List(OptionMatch), SelectOptions => Try(List(Str), [SelectOptionError(Str), ..e])
	select_option_with! = |page, selector, options, { force }| select_option_impl!(page, selector, options, Bool.False, force)

	## Focus an element, firing `focus` and `focusin` on it (and `blur` on
	## whatever had focus): Playwright's `focus`.
	##
	## ```
	## Playwright.focus!(page, "#email")?
	## ```
	focus! : Page([FocusError(Str), ..e]), Str => Try({}, [FocusError(Str), ..e])
	focus! = |page, selector| focus_impl!(page, selector, Bool.False)

	## Take focus away from an element, firing `blur` and `focusout` on it:
	## Playwright's `blur`. Nothing happens to an element without focus.
	##
	## ```
	## Playwright.blur!(page, "#email")?
	## ```
	blur! : Page([BlurError(Str), ..e]), Str => Try({}, [BlurError(Str), ..e])
	blur! = |page, selector| blur_impl!(page, selector, Bool.False)

	## Focus an element and type text character by character (keydown/keyup per char).
	## See [key_type_targetless!] for the page-level variant.
	##
	## ```
	## Playwright.key_type!(page, "#search", "hello")?
	## ```
	key_type! : Page([KeyTypeError(Str), ..e]), Str, Str => Try({}, [KeyTypeError(Str), ..e])
	key_type! = |page, selector, text| {
		params : PressSequentiallyParams
		params = { selector, text }
		msg = encode_request(msg_id, page.frame_guid, "type", params, page_deadline(page))
		exec_command!(page, msg, |m| KeyTypeError(m))
	}

	## Move the mouse to the center of an element.
	##
	## ```
	## Playwright.hover!(page, ".dropdown-trigger")?
	## ```
	hover! : Page([HoverError(Str), ..e]), Str => Try({}, [HoverError(Str), ..e])
	hover! = |page, selector| hover_impl!(page, selector, Bool.False)

	## Check if an element is visible. Returns immediately without waiting.
	##
	## ```
	## is_shown = Playwright.is_visible!(page, "#modal")?
	## ```
	is_visible! : Page([IsVisibleError(Str), IsVisibleNoResult, UnexpectedBoolResponse(Str), ..e]), Str => Try(Bool, [IsVisibleError(Str), IsVisibleNoResult, UnexpectedBoolResponse(Str), ..e])
	is_visible! = |page, selector| is_visible_impl!(page, selector, Bool.False)

	## Wait for an element to reach a specified state.
	##
	## ```
	## # Wait for element to appear (visible)
	## Playwright.wait_for!(page, "#dynamic-content", Visible)?
	##
	## # Wait for element to disappear (hidden)
	## Playwright.wait_for!(page, "text=Loading...", Hidden)?
	## ```
	wait_for! : Page([WaitForTimeout(Str), ..e]), Str, WaitForState => Try({}, [WaitForTimeout(Str), ..e])
	wait_for! = |page, selector, state| wait_for_impl!(page, selector, state, Bool.False)

	## Count elements matching a selector. Returns `0` if none match.
	##
	## ```
	## count = Playwright.query_count!(page, "ul.results li")?
	## ```
	query_count! : Page([QueryCountError(Str), QueryCountNoResult, UnexpectedIntResponse(Str), ..e]), Str => Try(U64, [QueryCountError(Str), QueryCountNoResult, UnexpectedIntResponse(Str), ..e])
	query_count! = |page, selector| {
		params : SelectorOnlyParams
		params = { selector, }
		msg = encode_request(msg_id, page.frame_guid, "queryCount", params, NoDeadline)
		read_child! = send_to_page!(page, msg)?

		response = read_until_int_response!(read_child!, msg_id)?

		match response.error {
			Ok(err) => Err(QueryCountError(err.error.message))
			Err(_) =>
				match response.result {
					Ok(result) => Ok(result.value)
					Err(_) => Err(QueryCountNoResult)
				}
			}
	}

	## Move the mouse to coordinates.
	##
	## ```
	## Playwright.mouse_move!(page, 100.0, 200.0)?
	## ```
	mouse_move! : Page([MouseMoveError(Str), InvalidCoordinates, ..e]), F64, F64 => Try({}, [MouseMoveError(Str), InvalidCoordinates, ..e])
	mouse_move! = |page, x, y|
		Playwright.mouse_move_with_steps!(page, x, y, 1)

	## Move the mouse to coordinates with interpolated steps.
	##
	## ```
	## Playwright.mouse_move_with_steps!(page, 100.0, 200.0, 10)?
	## ```
	mouse_move_with_steps! : Page([MouseMoveError(Str), InvalidCoordinates, ..e]), F64, F64, U64 => Try({}, [MouseMoveError(Str), InvalidCoordinates, ..e])
	mouse_move_with_steps! = |page, x, y, steps| {
		params : MouseMoveParams
		params = { x, y, steps }
		msg = encode_request_try(msg_id, page.page_guid, "mouseMove", params) ? |_| InvalidCoordinates
		exec_command!(page, msg, |m| MouseMoveError(m))
	}

	## Press the left mouse button at current position.
	##
	## ```
	## Playwright.mouse_down!(page)?
	## ```
	mouse_down! : Page([MouseDownError(Str), ..e]) => Try({}, [MouseDownError(Str), ..e])
	mouse_down! = |page| {
		params : MouseButtonParams
		params = { button: "left", clickCount: 1 }
		msg = encode_request(msg_id, page.page_guid, "mouseDown", params, NoDeadline)
		exec_command!(page, msg, |m| MouseDownError(m))
	}

	## Release the left mouse button at current position.
	##
	## ```
	## Playwright.mouse_up!(page)?
	## ```
	mouse_up! : Page([MouseUpError(Str), ..e]) => Try({}, [MouseUpError(Str), ..e])
	mouse_up! = |page| {
		params : MouseButtonParams
		params = { button: "left", clickCount: 1 }
		msg = encode_request(msg_id, page.page_guid, "mouseUp", params, NoDeadline)
		exec_command!(page, msg, |m| MouseUpError(m))
	}

	## Get the bounding box of an element. Waits for the element to be visible.
	##
	## ```
	## box = Playwright.bounding_box!(page, ".swiper")?
	## center_x = box.x + box.width / 2.0
	## center_y = box.y + box.height / 2.0
	## ```
	bounding_box! : Page([BoundingBoxError(Str), ElementNotFound, ElementNotVisible, WaitForTimeout(Str), ..e]), Str => Try(BoundingBox, [BoundingBoxError(Str), ElementNotFound, ElementNotVisible, WaitForTimeout(Str), ..e])
	bounding_box! = |page, selector| bounding_box_impl!(page, selector, Bool.False)

	## Tap an element. Requires `has_touch: Bool.True` context.
	##
	## ```
	## Playwright.tap!(page, "button#submit")?
	## ```
	tap! : Page([TapError(Str), ..e]), Str => Try({}, [TapError(Str), ..e])
	tap! = |page, selector| {
		params : SelectorParams
		params = { selector, strict: Bool.False }
		msg = encode_request(msg_id, page.frame_guid, "tap", params, page_deadline(page))
		exec_command!(page, msg, |m| TapError(m))
	}

	## Tap at coordinates. Requires `has_touch: Bool.True` context.
	##
	## ```
	## Playwright.touchscreen_tap!(page, 100.0, 200.0)?
	## ```
	touchscreen_tap! : Page([TouchscreenTapError(Str), InvalidCoordinates, ..e]), F64, F64 => Try({}, [TouchscreenTapError(Str), InvalidCoordinates, ..e])
	touchscreen_tap! = |page, x, y| {
		params : TouchTapParams
		params = { x, y }
		msg = encode_request_try(msg_id, page.page_guid, "touchscreenTap", params) ? |_| InvalidCoordinates
		exec_command!(page, msg, |m| TouchscreenTapError(m))
	}

	## Execute JavaScript and return the string result.
	##
	## Playwright gives an evaluation no deadline, so it waits as long as the
	## page takes to answer, and one sent while the page is between two
	## documents can wait forever. Read the page with it once a wait or an
	## assert says the page is there, and never navigate with it: use
	## [navigate!], [go_back!], [go_forward!] or [reload!].
	##
	## ```
	## title = Playwright.evaluate!(page, "document.title")?
	## ```
	##
	## Only string results are supported. Convert other types in JS:
	##
	## ```
	## count = Playwright.evaluate!(page, "String(document.querySelectorAll('li').length)")?
	## ```
	evaluate! : Page([EvaluateReturnedNull, EvaluateError(Str), DecodeError, ..e]), Str => Try(Str, [EvaluateReturnedNull, EvaluateError(Str), DecodeError, ..e])
	evaluate! = |page, expression| {
		match exec_nullable_string_command!(page, evaluate_bytes(msg_id, page.frame_guid, expression), |m| EvaluateError(m))? {
			Ok(value) => Ok(value)
			Err(ValueIsNull) => Err(EvaluateReturnedNull)
		}
	}

	## Simulate a touch scroll gesture using CDP's `Input.synthesizeScrollGesture`.
	## This goes through Chrome's compositor touch handling pipeline, the same
	## path used by the GPU benchmarking system for real touch gesture simulation.
	## Triggers native scrolling and respects `touch-action` CSS.
	## Requires `has_touch: Bool.True` context.
	##
	## ```
	## Playwright.touch_scroll!(page, { start_x: 100.0, start_y: 400.0, end_x: 100.0, end_y: 200.0 })?
	## ```
	touch_scroll! : Page([InvalidCoordinates, ..e]), Gesture => Try({}, [InvalidCoordinates, ..e])
	touch_scroll! = |page, { start_x, start_y, end_x, end_y }| {
		context = page.context
		browser = context.browser
		write_child! = browser.write_stdin!
		read_chunk! = browser.read_chunk!

		# Create a CDP session
		cdp_params : CdpSessionParams
		cdp_params = { page: { guid: page.page_guid } }
		cdp_msg = encode_request(msg_id, context.context_guid, "newCDPSession", cdp_params, NoDeadline)
		send_message!(write_child!, cdp_msg)?

		{ guid: cdp_session_guid, rest } = read_until_create_guid!(read_chunk!, "CDPSession", [])?
		_cdp_response = read_until_response!({ ..page_link(page), pending: rest }, msg_id)?

		# synthesizeScrollGesture distances: the vector the finger moves
		x_distance = end_x - start_x
		y_distance = end_y - start_y

		scroll_params : CdpScrollGestureSendParams
		scroll_params = {
			method: "Input.synthesizeScrollGesture",
			params: {
				x: start_x,
				y: start_y,
				xDistance: x_distance,
				yDistance: y_distance,
			},
		}
		scroll_msg = encode_request_try(msg_id, cdp_session_guid, "send", scroll_params) ? |_| InvalidCoordinates
		send_message!(write_child!, scroll_msg)?
		_response = read_until_response!(page_link(page), msg_id)?

		# Detach the CDP session
		detach_msg = encode_request(msg_id, cdp_session_guid, "detach", {}, NoDeadline)
		send_message!(write_child!, detach_msg)?
		_detach_response = read_until_response!(page_link(page), msg_id)?

		Ok({})
	}

	## Give the page a virtual WebAuthn authenticator, through CDP's
	## `WebAuthn` domain (Chromium only): a platform authenticator with
	## resident keys that verifies its user, as Face ID or Touch ID does, and
	## answers every request at once, without a prompt. Passkeys the page
	## saves go to it, and the page signs in with them. It lives until
	## [remove_virtual_authenticator!] or the page closes.
	##
	## ```
	## authenticator = page.add_virtual_authenticator!()?
	## # ... the page saves a passkey ...
	## credentials = authenticator.credentials!()?
	## ```
	add_virtual_authenticator! : Page([VirtualAuthenticatorFailed(Str), ..e]) => Try(VirtualAuthenticator([VirtualAuthenticatorFailed(Str), ..e]), [VirtualAuthenticatorFailed(Str), ..e])
	add_virtual_authenticator! = |page| {
		context = page.context
		browser = context.browser
		write_child! = browser.write_stdin!
		read_chunk! = browser.read_chunk!

		cdp_params : CdpSessionParams
		cdp_params = { page: { guid: page.page_guid } }
		send_message!(write_child!, encode_request(msg_id, context.context_guid, "newCDPSession", cdp_params, NoDeadline))?
		{ guid: session_guid, rest } = read_until_create_guid!(read_chunk!, "CDPSession", [])?
		_cdp_response = read_until_response!({ ..page_link(page), pending: rest }, msg_id)?

		enable : CdpSend({ enableUI : Bool })
		enable = { method: "WebAuthn.enable", params: { enableUI: Bool.False } }
		send_message!(write_child!, encode_request(msg_id, session_guid, "send", enable, NoDeadline))?
		read_until_id!(page_link(page), msg_id, |bytes| cdp_result(bytes, |_| Ok({})))?

		add : CdpSend({ options : CdpAuthenticatorOptions })
		add = {
			method: "WebAuthn.addVirtualAuthenticator",
			params: {
				options: {
					protocol: "ctap2",
					transport: "internal",
					hasResidentKey: Bool.True,
					hasUserVerification: Bool.True,
					isUserVerified: Bool.True,
					automaticPresenceSimulation: Bool.True,
				},
			},
		}
		send_message!(write_child!, encode_request(msg_id, session_guid, "send", add, NoDeadline))?
		authenticator_id = read_until_id!(
			page_link(page),
			msg_id,
			|bytes|
				cdp_result(
					bytes,
					|result_bytes| {
						added : Try(CdpAddedAuthenticator, [DecodeError])
						added = decode_json(result_bytes)
						added.map_ok(|a| a.result.result.authenticatorId)
					},
				),
		)?

		Ok(VirtualAuthenticator.{ page, session_guid, authenticator_id })
	}

	## The passkeys a virtual authenticator holds, in the order it made them.
	virtual_credentials! : VirtualAuthenticator([VirtualAuthenticatorFailed(Str), ..e]) => Try(List(VirtualCredential), [VirtualAuthenticatorFailed(Str), ..e])
	virtual_credentials! = |authenticator| {
		page = authenticator.page
		get : CdpSend({ authenticatorId : Str })
		get = { method: "WebAuthn.getCredentials", params: { authenticatorId: authenticator.authenticator_id } }
		send_message!(page.context.browser.write_stdin!, encode_request(msg_id, authenticator.session_guid, "send", get, NoDeadline))?
		read_until_id!(
			page_link(page),
			msg_id,
			|bytes|
				cdp_result(
					bytes,
					|result_bytes| {
						got : Try(CdpCredentials, [DecodeError])
						got = decode_json(result_bytes)
						got.map_ok(
							|g|
								g.result.result.credentials.map(
									|c| {
										credential_id: c.credentialId,
										rp_id: c.rpId ?? "",
										user_handle: c.userHandle ?? "",
										is_resident: c.isResidentCredential,
										sign_count: c.signCount,
									},
								),
						)
					},
				),
		)
	}

	## Remove a virtual authenticator, with its passkeys, and close its CDP
	## session.
	remove_virtual_authenticator! : VirtualAuthenticator([VirtualAuthenticatorFailed(Str), ..e]) => Try({}, [VirtualAuthenticatorFailed(Str), ..e])
	remove_virtual_authenticator! = |authenticator| {
		page = authenticator.page
		write_child! = page.context.browser.write_stdin!
		remove : CdpSend({ authenticatorId : Str })
		remove = { method: "WebAuthn.removeVirtualAuthenticator", params: { authenticatorId: authenticator.authenticator_id } }
		send_message!(write_child!, encode_request(msg_id, authenticator.session_guid, "send", remove, NoDeadline))?
		read_until_id!(page_link(page), msg_id, |bytes| cdp_result(bytes, |_| Ok({})))?

		detach_msg = encode_request(msg_id, authenticator.session_guid, "detach", {}, NoDeadline)
		send_message!(write_child!, detach_msg)?
		_detach_response = read_until_response!(page_link(page), msg_id)?
		Ok({})
	}

	## Swipe from one point to another with a real compositor-level touch
	## gesture (CDP `Input.synthesizeScrollGesture` with `gestureSourceType:
	## "touch"`). Unlike [touch_scroll!] (whose "default" source is a mouse
	## wheel on desktop) this produces genuine touch input, so the browser
	## fires the full pointer-event sequence (pointerdown/move/up, or
	## pointercancel when it claims the gesture for scrolling per
	## `touch-action`) exactly as a finger would. Use it to drive JS
	## pointer/touch handlers. Use [touch_scroll!] to test wheel-style native
	## scrolling. Requires `has_touch: Bool.True` context.
	##
	## ```
	## Playwright.touch_swipe!(page, { start_x: 400.0, start_y: 300.0, end_x: 100.0, end_y: 300.0 })?
	## ```
	touch_swipe! : Page([InvalidCoordinates, ..e]), Gesture => Try({}, [InvalidCoordinates, ..e])
	touch_swipe! = |page, { start_x, start_y, end_x, end_y }| {
		context = page.context
		browser = context.browser
		write_child! = browser.write_stdin!
		read_chunk! = browser.read_chunk!

		# Create a CDP session
		cdp_params : CdpSessionParams
		cdp_params = { page: { guid: page.page_guid } }
		cdp_msg = encode_request(msg_id, context.context_guid, "newCDPSession", cdp_params, NoDeadline)
		send_message!(write_child!, cdp_msg)?

		{ guid: cdp_session_guid, rest } = read_until_create_guid!(read_chunk!, "CDPSession", [])?
		_cdp_response = read_until_response!({ ..page_link(page), pending: rest }, msg_id)?

		# synthesizeScrollGesture distances: the vector the finger moves
		x_distance = end_x - start_x
		y_distance = end_y - start_y

		swipe_params : CdpSwipeGestureSendParams
		swipe_params = {
			method: "Input.synthesizeScrollGesture",
			params: {
				x: start_x,
				y: start_y,
				xDistance: x_distance,
				yDistance: y_distance,
				gestureSourceType: "touch",
				# A fling would keep synthesizing inertia events after the
				# finger lifts, making assertions timing-dependent.
				preventFling: Bool.True,
			},
		}
		swipe_msg = encode_request_try(msg_id, cdp_session_guid, "send", swipe_params) ? |_| InvalidCoordinates
		send_message!(write_child!, swipe_msg)?
		_response = read_until_response!(page_link(page), msg_id)?

		# Detach the CDP session
		detach_msg = encode_request(msg_id, cdp_session_guid, "detach", {}, NoDeadline)
		send_message!(write_child!, detach_msg)?
		_detach_response = read_until_response!(page_link(page), msg_id)?

		Ok({})
	}

	## Drag from one point to another using synthetic JavaScript touch events.
	## Fires JS `addEventListener` handlers but does NOT trigger native browser
	## scrolling. Use [touch_scroll!] for testing native scroll behavior.
	## Requires `has_touch: Bool.True` context.
	##
	## ```
	## Playwright.touch_drag!(page, { start_x: 100.0, start_y: 200.0, end_x: 300.0, end_y: 200.0 })?
	## ```
	touch_drag! : Page([TouchDragError(Str), InvalidCoordinates, DecodeError, EvaluateReturnedNull, EvaluateError(Str), ..e]), Gesture => Try({}, [TouchDragError(Str), InvalidCoordinates, DecodeError, EvaluateReturnedNull, EvaluateError(Str), ..e])
	touch_drag! = |page, { start_x, start_y, end_x, end_y }| {
		# A JSON number is always a valid JS literal, and NaN/Infinity fail to
		# serialize, so this both validates and escapes the coordinates before
		# they land in JS source (the CDP gesture messages get the same check
		# from serializing their params).
		start_x_js = Json.to_str_try(start_x) ? |_| InvalidCoordinates
		start_y_js = Json.to_str_try(start_y) ? |_| InvalidCoordinates
		end_x_js = Json.to_str_try(end_x) ? |_| InvalidCoordinates
		end_y_js = Json.to_str_try(end_y) ? |_| InvalidCoordinates
		js =
			\\(() => {
			\\    const startX = ${start_x_js};
			\\    const startY = ${start_y_js};
			\\    const endX = ${end_x_js};
			\\    const endY = ${end_y_js};
			\\
			\\    const el = document.elementFromPoint(startX, startY);
			\\    if (!el) return 'ElementNotFound';
			\\
			\\    let touchId = 1;
			\\
			\\    function dispatchTouchEvent(type, x, y, hasTouches) {
			\\        const touch = new Touch({
			\\            identifier: touchId,
			\\            target: el,
			\\            clientX: x,
			\\            clientY: y,
			\\            pageX: x,
			\\            pageY: y,
			\\            screenX: x,
			\\            screenY: y,
			\\        });
			\\
			\\        const evt = new TouchEvent(type, {
			\\            bubbles: true,
			\\            cancelable: true,
			\\            view: window,
			\\            touches: hasTouches ? [touch] : [],
			\\            targetTouches: hasTouches ? [touch] : [],
			\\            changedTouches: [touch],
			\\        });
			\\
			\\        el.dispatchEvent(evt);
			\\    }
			\\
			\\    dispatchTouchEvent('touchstart', startX, startY, true);
			\\
			\\    const steps = 5;
			\\    for (let i = 1; i <= steps; i++) {
			\\        const x = startX + (endX - startX) * (i / steps);
			\\        const y = startY + (endY - startY) * (i / steps);
			\\        dispatchTouchEvent('touchmove', x, y, true);
			\\    }
			\\
			\\    dispatchTouchEvent('touchend', endX, endY, false);
			\\
			\\    return 'ok';
			\\})()
		result = Playwright.evaluate!(page, js)?
		if result == "ok" {
			Ok({})
		} else {
			Err(TouchDragError(result))
		}
	}

	## Focus an element and press a key (keydown + keyup).
	## See [key_press_targetless!] for the page-level variant.
	##
	## ```
	## Playwright.key_press!(page, "#my-input", Enter, [])?
	## Playwright.key_press!(page, "#my-input", KeyA, [Control])?
	## ```
	key_press! : Page([KeyPressError(Str), ..e]), Str, Key, List(Modifier) => Try({}, [KeyPressError(Str), ..e])
	key_press! = |page, selector, key, modifiers| {
		params : KeyPressParams
		params = { selector, key: key_combo_str(key, modifiers) }
		msg = encode_request(msg_id, page.frame_guid, "press", params, page_deadline(page))
		exec_command!(page, msg, |m| KeyPressError(m))
	}

	## Press a key at the page level (keydown + keyup, no focus change).
	##
	## ```
	## Playwright.key_press_targetless!(page, Escape, [])?
	## Playwright.key_press_targetless!(page, KeyA, [Control, Shift])?
	## ```
	key_press_targetless! : Page([KeyPressError(Str), ..e]), Key, List(Modifier) => Try({}, [KeyPressError(Str), ..e])
	key_press_targetless! = |page, key, modifiers| {
		params : KeyboardKeyParams
		params = { key: key_combo_str(key, modifiers) }
		msg = encode_request(msg_id, page.page_guid, "keyboardPress", params, NoDeadline)
		exec_command!(page, msg, |m| KeyPressError(m))
	}

	## Hold down a key at the page level. Use with [key_up_targetless!] to release.
	##
	## Prefer [key_press_targetless!] with modifiers for simple combos.
	## Use [key_down_targetless!] / [key_up_targetless!] when modifier state
	## must span multiple actions (e.g., Shift+click sequences).
	##
	## ```
	## Playwright.key_down_targetless!(page, Shift)?
	## Playwright.click!(page, "#item1")?
	## Playwright.click!(page, "#item3")?
	## Playwright.key_up_targetless!(page, Shift)?
	## ```
	key_down_targetless! : Page([KeyDownError(Str), ..e]), Key => Try({}, [KeyDownError(Str), ..e])
	key_down_targetless! = |page, key| {
		params : KeyboardKeyParams
		params = { key: key_to_str(key) }
		msg = encode_request(msg_id, page.page_guid, "keyboardDown", params, NoDeadline)
		exec_command!(page, msg, |m| KeyDownError(m))
	}

	## Release a key at the page level. Use after [key_down_targetless!].
	##
	## ```
	## Playwright.key_up_targetless!(page, Control)?
	## ```
	key_up_targetless! : Page([KeyUpError(Str), ..e]), Key => Try({}, [KeyUpError(Str), ..e])
	key_up_targetless! = |page, key| {
		params : KeyboardKeyParams
		params = { key: key_to_str(key) }
		msg = encode_request(msg_id, page.page_guid, "keyboardUp", params, NoDeadline)
		exec_command!(page, msg, |m| KeyUpError(m))
	}

	## Type text at the page level (keydown/keyup per char, no focus change).
	## See [key_type!] for the targeted variant that focuses an element first.
	##
	## ```
	## Playwright.key_type_targetless!(page, "Hello, World!")?
	## ```
	key_type_targetless! : Page([KeyTypeError(Str), ..e]), Str => Try({}, [KeyTypeError(Str), ..e])
	key_type_targetless! = |page, text| {
		params : KeyboardTypeParams
		params = { text, }
		msg = encode_request(msg_id, page.page_guid, "keyboardType", params, NoDeadline)
		exec_command!(page, msg, |m| KeyTypeError(m))
	}

	## Close the browser and terminate the driver process.
	##
	## ```
	## browser.close!()?
	## ```
	close! : Browser(err) => Try({}, [CloseFailed(Str), ..e])
	close! = |browser| {
		write_child! = browser.write_stdin!

		# Ask the driver to close the browser, and wait for it to say it did.
		# Killing the driver alone is not enough: it leaves the browser to
		# notice its pipe closing (Chromium's --remote-debugging-pipe,
		# Firefox's juggler pipe, WebKit's inspector pipe), which Chromium's
		# headless shell does and its full build does not. A full Chromium
		# then outlives the program that launched it. Closing through the
		# driver is what makes the browser go away for every build, because
		# the driver terminates the process itself.
		#
		# Failures here are deliberately dropped: if the driver is already
		# gone there is nothing to close, and the kill below is the answer
		# either way.
		close_msg = encode_request(msg_id, browser.browser_guid, "close", {}, NoDeadline)
		_ = send_message!(write_child!, close_msg)
		_ = read_until_response!(browser_link(browser), msg_id)

		# Then take the driver down and reap it. A program that never reaches
		# close! is covered by the same driver: `run-driver` exits on stdin
		# EOF and takes its browsers with it, and the platform ends a child
		# whose last reference is gone. tests/leak/ checks both routes on
		# every OS. Closing an already-closed driver succeeds, so calling
		# this twice is not an error.
		#
		# The platform error is carried as a Str rather than as the error value
		# itself. Returning CloseFailed(err) makes the app's error union contain
		# itself (platform errors are open unions, so `err` unifies with the
		# union CloseFailed lands in) and the compiler rejects that as an
		# anonymous recursive type.
		close_driver! = browser.close_child!
		match close_driver!({}) {
			Ok(_) => Ok({})
			Err(e) => Err(CloseFailed(Str.inspect(e)))
		}
	}

	## A checkable expectation about an [Element], [Elements] or [Page],
	## built by their claim methods ([Element.has_text], [Elements.has_count],
	## [Page.has_title], ...) and run by [assert!] or [assert_with!]. Building
	## a claim is pure and sends nothing to the driver, so claims are plain
	## values: name one, pass it around, assert it as often as needed.
	Claim(err) : PlaywrightClaim(err)

	## Where a claim's re-check deadline comes from: the page's [Timeout]
	## (what [assert!] uses), a per-assert override, or no limit at all.
	## `NoTimeout` re-checks forever, so a claim that never holds hangs the
	## test: reserve it for claims something else is guaranteed to resolve.
	AssertTimeout : [PageTimeout, TimeoutMilliseconds(U64), NoTimeout]

	## Options for [assert_with!]. Every field carries a default, so a call
	## spells only what it changes, the way [LaunchOptions] describes.
	##
	## `label` is prepended to `AssertionFailed`'s message, naming the intent
	## a bare selector cannot: with several asserts on one selector in a test,
	## `label: "listener detached"` says which claim failed and why it
	## matters.
	AssertOptions := {
		timeout : AssertTimeout ?? PageTimeout,
		label : Str ?? "",
	}

	## Check a claim against the live page.
	##
	## ```
	## assert!(page.find("h1").has_text("Welcome"))?
	## assert!(page.find("h1").not_has_text("Error"))?
	## assert!(page.find_all("nav a").has_count(5))?
	## assert!(page.find_all(".item").none_contains_text("Error"))?
	## assert!(page.has_title("Checkout"))?
	## ```
	assert! : Claim([AssertionFailed(Str), ..e]) => Try({}, [AssertionFailed(Str), ..e])
	assert! = |claim| (claim.run!)(PageTimeout)

	## [assert!], with options: a per-assert timeout, a label naming the
	## claim's intent in its failure message, or both.
	##
	## ```
	## assert_with!(page.find("h1").exists(), { timeout: TimeoutMilliseconds(5000) })?
	## assert_with!(page.find("#keys-seen").has_text("Keys seen: 5"), { label: "listener detached" })?
	## ```
	##
	## The timeout bounds the driver-backed claims exactly. The quantified
	## claims ([Elements.all_has_text] and friends) judge a single read, as
	## their docs describe, so for them it bounds each read rather than the
	## claim as a whole.
	assert_with! : Claim([AssertionFailed(Str), ..e]), AssertOptions => Try({}, [AssertionFailed(Str), ..e])
	assert_with! = |claim, { timeout, label }|
		match (claim.run!)(timeout) {
			Ok({}) => Ok({})
			Err(AssertionFailed(msg)) if !label.is_empty() => Err(AssertionFailed("${label}: ${msg}"))
			Err(other) => Err(other)
		}

	## Whether a quantified claim must hold for every match, for at least
	## one, or for none of them.
	Quantifier : [All, Any, None]

	## The driver-backed quantified claims: a quantifier over a property the
	## selector engine can express (text, visibility) is a retried count
	## claim on the selector composed with a filter engine. `filter` picks
	## the matches satisfying the property, `counter_filter` the
	## counterexamples.

	filtered_any : Elements(AssertError(e)), Str, Str -> Claim(AssertError(e))
	filtered_any = |els, filter, want| Claim.{
		run!: |t| expect_count_impl!(els.page, t, "${els.selector} >> ${filter}", 0, Bool.True, |_r|
			"${els.selector}: expected some match ${want}, but none did"),
	}

	filtered_none : Elements(AssertError(e)), Str, Str -> Claim(AssertError(e))
	filtered_none = |els, filter, want| Claim.{
		run!: |t| expect_count_impl!(els.page, t, "${els.selector} >> ${filter}", 0, Bool.False, |r| match r {
			Received(got) => "${els.selector}: expected no match ${want}, but ${got} did"
			_ => "${els.selector}: expected no match ${want}"
		}),
	}

	filtered_all : Elements(AssertError(e)), Str, Str -> Claim(AssertError(e))
	filtered_all = |els, counter_filter, want| Claim.{
		# Non-vacuous, so an empty set fails: two sequential retried checks,
		# like two asserts in a row. First that anything matches at all, then
		# that no counterexample does. Each check waits on its own, so a
		# claim that never holds can take up to two timeouts.
		run!: |t| {
			expect_count_impl!(els.page, t, els.selector, 0, Bool.True, |_r|
				"${els.selector}: expected every match ${want}, but nothing matched the selector")?
			expect_count_impl!(els.page, t, "${els.selector} >> ${counter_filter}", 0, Bool.False, |r| match r {
				Received(got) => "${els.selector}: expected every match ${want}, but ${got} did not"
				_ => "${els.selector}: expected every match ${want}"
			})
		},
	}

	## Build the client-side quantified claims from one value read per match
	## plus a quantifier. One helper per read the claims are judged on.

	value_claim : Elements(ValueAssertError(e)), Quantifier, Str, (Str -> Bool) -> Claim(ValueAssertError(e))
	value_claim = |els, quantifier, want, ok| Claim.{
		run!: |_t| {
			n = els.count!()?
			got = Playwright.collect!(els, 0, n, [], |el| el.value!())?
			Playwright.judge(els.selector, quantifier, got, want, ok)
		},
	}

	attr_claim : Elements(AttrAssertError(e)), Quantifier, Str, Str, (Str -> Bool) -> Claim(AttrAssertError(e))
	attr_claim = |els, quantifier, name, want, ok| Claim.{
		run!: |_t| {
			n = els.count!()?
			got = Playwright.collect!(els, 0, n, [], |el| el.attribute!(name))?
			Playwright.judge(els.selector, quantifier, got, want, ok)
		},
	}

	## Apply a quantifier to the values read from each match.
	##
	## An empty set is handled differently per quantifier, and deliberately
	## so. `All` and `Any` claim something is present and has a property, so
	## an empty set fails: the usual reason a set is empty is a selector
	## typo, and passing vacuously would make the test assert nothing. `None`
	## claims an absence, and an empty set is the strongest form of that
	## absence, so it passes.
	judge : Str, Quantifier, List(Str), Str, (Str -> Bool) -> Try({}, [AssertionFailed(Str), ..e])
	judge = |selector, quantifier, got, want, ok|
		if List.is_empty(got) {
			match quantifier {
				None => Ok({})
				_ => Err(AssertionFailed("${selector}: expected ${want}, but nothing matched the selector"))
			}
		} else {
			match quantifier {
				All =>
					if List.all(got, ok) {
						Ok({})
					} else {
						Err(AssertionFailed("${selector}: expected every match ${want}, got ${Str.inspect(got)}"))
					}
				Any =>
					if List.any(got, ok) {
						Ok({})
					} else {
						Err(AssertionFailed("${selector}: expected some match ${want}, got ${Str.inspect(got)}"))
					}
				None =>
					if List.any(got, ok) {
						Err(AssertionFailed("${selector}: expected no match ${want}, got ${Str.inspect(got)}"))
					} else {
						Ok({})
					}
			}
		}

	## Read one value per match, in document order. Indexes straight into the
	## `>> nth=` selector rather than going through [Elements.nth], which takes
	## an I64 the loop counter would have to be converted to.
	collect! : Elements(err), U64, U64, List(a), (Element(err) => Try(a, err)) => Try(List(a), err)
	collect! = |els, i, n, acc, read!|
		if i >= n {
			Ok(acc)
		} else {
			el = Element.{ page: els.page, selector: "${els.selector} >> nth=${i.to_str()}", which: Only }
			value = read!(el)?
			collect!(els, i + 1, n, List.append(acc, value), read!)
		}

	## The selector an [Element] actually sends to the driver. `Nth` becomes
	## Playwright's own `>> nth=` selector suffix, which counts from the end
	## for negative indices.
	resolve : Element(err) -> Str
	resolve = |el|
		match el.which {
			Only => el.selector
			Nth(i) => "${el.selector} >> nth=${i.to_str()}"
		}
}

# Browser, Context, Page, Element, Elements and Claim, which `Playwright`
# names by aliases (`Playwright.Page` is `PlaywrightPage`). They carry methods
# named like `Playwright`'s own functions (`page.click!` and
# `Playwright.click!`), and a method of a type nested in `Playwright` shadows
# the function of the same name, which roc warns about since 165a1ba. Out
# here they shadow nothing. Roc's builtins do the same with Str's problem
# types.

PlaywrightBrowser(err) := {
	write_stdin! : List(U8) => Try({}, err),
	read_chunk! : {} => Try(List(U8), err),
	close_child! : {} => Try({}, err),
	browser_guid : Str,
	timeout : Timeout,
}.{
	# Playwright functions that take a Browser first, forwarded so they stay methods (roc-lang/roc#12685).
	new_context! = |browser| Playwright.new_context!(browser)
	new_context_with! = |browser, options| Playwright.new_context_with!(browser, options)
	close! = |browser| Playwright.close!(browser)
}

PlaywrightContext(err) := {
	browser : Browser(err),
	context_guid : Str,
	has_touch : Bool,
}.{
	# Playwright functions that take a Context first, forwarded so they stay methods (roc-lang/roc#12685).
	new_page! = |context| Playwright.new_page!(context)
}

PlaywrightPage(err) := {
	context : Context(err),
	page_guid : Str,
	frame_guid : Str,
	## The request rules in force, innermost [with_routes!] block first.
	## Answered while a command on this page waits for its response.
	routes : List(RouteRule),
}.{
	# Playwright functions that take a Page first, forwarded so they stay methods (roc-lang/roc#12685).
	with_routes! = |page, rules, body!| Playwright.with_routes!(page, rules, body!)
	release! = |page, answer| Playwright.release!(page, answer)
	navigate! = |page, url| Playwright.navigate!(page, url)
	navigate_with! = |page, options| Playwright.navigate_with!(page, options)
	go_back! = |page| Playwright.go_back!(page)
	go_forward! = |page| Playwright.go_forward!(page)
	reload! = |page| Playwright.reload!(page)
	get_title! = |page| Playwright.get_title!(page)
	text_content! = |page, selector| Playwright.text_content!(page, selector)
	input_value! = |page, selector| Playwright.input_value!(page, selector)
	get_attribute! = |page, selector, attribute_name| Playwright.get_attribute!(page, selector, attribute_name)
	click! = |page, selector| Playwright.click!(page, selector)
	check! = |page, selector| Playwright.check!(page, selector)
	uncheck! = |page, selector| Playwright.uncheck!(page, selector)
	set_checked! = |page, selector, desired| Playwright.set_checked!(page, selector, desired)
	fill! = |page, selector, value| Playwright.fill!(page, selector, value)
	set_input_files! = |page, selector, input_files| Playwright.set_input_files!(page, selector, input_files)
	select_option! = |page, selector, options| Playwright.select_option!(page, selector, options)
	select_option_with! = |page, selector, options, with_options| Playwright.select_option_with!(page, selector, options, with_options)
	focus! = |page, selector| Playwright.focus!(page, selector)
	blur! = |page, selector| Playwright.blur!(page, selector)
	key_type! = |page, selector, text| Playwright.key_type!(page, selector, text)
	hover! = |page, selector| Playwright.hover!(page, selector)
	is_visible! = |page, selector| Playwright.is_visible!(page, selector)
	wait_for! = |page, selector, state| Playwright.wait_for!(page, selector, state)
	query_count! = |page, selector| Playwright.query_count!(page, selector)
	mouse_move! = |page, x, y| Playwright.mouse_move!(page, x, y)
	mouse_move_with_steps! = |page, x, y, steps| Playwright.mouse_move_with_steps!(page, x, y, steps)
	mouse_down! = |page| Playwright.mouse_down!(page)
	mouse_up! = |page| Playwright.mouse_up!(page)
	bounding_box! = |page, selector| Playwright.bounding_box!(page, selector)
	tap! = |page, selector| Playwright.tap!(page, selector)
	touchscreen_tap! = |page, x, y| Playwright.touchscreen_tap!(page, x, y)
	evaluate! = |page, expression| Playwright.evaluate!(page, expression)
	touch_scroll! = |page, options| Playwright.touch_scroll!(page, options)
	touch_swipe! = |page, options| Playwright.touch_swipe!(page, options)
	touch_drag! = |page, options| Playwright.touch_drag!(page, options)
	add_virtual_authenticator! = |page| Playwright.add_virtual_authenticator!(page)
	key_press! = |page, selector, key, modifiers| Playwright.key_press!(page, selector, key, modifiers)
	key_press_targetless! = |page, key, modifiers| Playwright.key_press_targetless!(page, key, modifiers)
	key_down_targetless! = |page, key| Playwright.key_down_targetless!(page, key)
	key_up_targetless! = |page, key| Playwright.key_up_targetless!(page, key)
	key_type_targetless! = |page, text| Playwright.key_type_targetless!(page, text)

	## The one element matching `selector`, for acting on or asserting
	## against. Lazy: nothing is sent to the driver until you use it.
	##
	## Strict, like Playwright's locators: if the selector turns out to
	## match more than one element, actions and assertions on it fail
	## instead of silently picking the first match. Use [Page.find_all]
	## when several matches are expected.
	##
	## ```
	## page.find("#username").fill!("alice")?
	## assert!(page.find("h1").has_text("Welcome"))?
	## ```
	find : Page(err), Str -> Element(err)
	find = |page, selector| Element.{ page, selector, which: Only }

	## Every element matching `selector`, possibly none. Has no actions.
	## Narrow to a single one with [Elements.first], [Elements.last] or
	## [Elements.nth].
	##
	## ```
	## assert!(page.find_all("nav a").has_count(5))?
	## page.find_all("nav a").first().click!()?
	## ```
	find_all : Page(err), Str -> Elements(err)
	find_all = |page, selector| Elements.{ page, selector }

	## The fake clock of the page's browser context, for testing code that
	## reads the time or waits on timers. The page keeps the real clock
	## until a [Clock] call changes it, usually [Clock.install!]. Lazy like
	## [Page.find]: nothing is sent to the driver until you use it.
	##
	## Inside a [with_routes!] block, take the clock from the block's page
	## (`routed.clock()`), like everything else in the block.
	##
	## ```
	## clock = page.clock()
	## clock.install_at!("2024-02-02T08:00:00Z")?
	## clock.pause_at!("2024-02-02T10:00:00Z")?
	## page.navigate!(url)?
	## clock.run_for!(Duration.seconds(2))?
	## assert!(page.find("#toast").is_hidden())?
	## ```
	clock : Page(err) -> Clock(err)
	clock = |page| Clock.{ page }

	## The page's `localStorage`, for the origin it shows. Lazy like
	## [Page.find].
	##
	## ```
	## token = page.local_storage().get_item!("token")?
	## ```
	local_storage : Page(err) -> WebStorage(err)
	local_storage = |page| WebStorage.{ page, kind: Local }

	## The page's `sessionStorage`, for the origin it shows. Lazy like
	## [Page.find].
	##
	## ```
	## page.session_storage().set_item!("step", "2")?
	## ```
	session_storage : Page(err) -> WebStorage(err)
	session_storage = |page| WebStorage.{ page, kind: Session }

	## Claims about the page itself, for [assert!]. Asserting one
	## re-checks the page until it holds or the timeout expires (the
	## page's [Timeout], unless [assert_with!] overrides it), like the
	## claims on [Element].

	## The document title is exactly `want`, after normalizing whitespace.
	has_title : Page(AssertError(e)), Str -> Claim(AssertError(e))
	has_title = |page, want| Claim.{
		run!: |t| expect_page_text_impl!(page, t, "to.have.title", want, Bool.False, Bool.True, Bool.False, |r| match r {
			Received(got) => "expected page title \"${want}\", got \"${got}\""
			_ => "expected page title \"${want}\""
		}),
	}

	not_has_title : Page(AssertError(e)), Str -> Claim(AssertError(e))
	not_has_title = |page, want| Claim.{
		run!: |t| expect_page_text_impl!(page, t, "to.have.title", want, Bool.False, Bool.True, Bool.True, |_r|
			"expected page title other than \"${want}\""),
	}

	## The document title contains `want` as a substring, after
	## normalizing whitespace.
	title_contains : Page(AssertError(e)), Str -> Claim(AssertError(e))
	title_contains = |page, want| Claim.{
		run!: |t| expect_page_text_impl!(page, t, "to.have.title", want, Bool.True, Bool.True, Bool.False, |r| match r {
			Received(got) => "expected page title containing \"${want}\", got \"${got}\""
			_ => "expected page title containing \"${want}\""
		}),
	}

	not_title_contains : Page(AssertError(e)), Str -> Claim(AssertError(e))
	not_title_contains = |page, want| Claim.{
		run!: |t| expect_page_text_impl!(page, t, "to.have.title", want, Bool.True, Bool.True, Bool.True, |r| match r {
			Received(got) => "expected page title not containing \"${want}\", got \"${got}\""
			_ => "expected page title not containing \"${want}\""
		}),
	}

	## The document title matches the regular expression, which may be
	## found anywhere in the title: anchor with `^` and `$` to claim all
	## of it. An invalid pattern fails immediately with `ExpectError`.
	title_matches : Page(AssertError(e)), Str -> Claim(AssertError(e))
	title_matches = |page, regex| Claim.{
		run!: |t| expect_page_regex_impl!(page, t, "to.have.title", regex, Bool.False, |r| match r {
			Received(got) => "expected page title matching /${regex}/, got \"${got}\""
			_ => "expected page title matching /${regex}/"
		}),
	}

	not_title_matches : Page(AssertError(e)), Str -> Claim(AssertError(e))
	not_title_matches = |page, regex| Claim.{
		run!: |t| expect_page_regex_impl!(page, t, "to.have.title", regex, Bool.True, |r| match r {
			Received(got) => "expected page title not matching /${regex}/, got \"${got}\""
			_ => "expected page title not matching /${regex}/"
		}),
	}

	## The page URL is exactly `want`, as the browser reports it, so
	## normally with a trailing slash after a bare host.
	has_url : Page(AssertError(e)), Str -> Claim(AssertError(e))
	has_url = |page, want| Claim.{
		run!: |t| expect_page_text_impl!(page, t, "to.have.url", want, Bool.False, Bool.False, Bool.False, |r| match r {
			Received(got) => "expected page url \"${want}\", got \"${got}\""
			_ => "expected page url \"${want}\""
		}),
	}

	not_has_url : Page(AssertError(e)), Str -> Claim(AssertError(e))
	not_has_url = |page, want| Claim.{
		run!: |t| expect_page_text_impl!(page, t, "to.have.url", want, Bool.False, Bool.False, Bool.True, |_r|
			"expected page url other than \"${want}\""),
	}

	## The page URL contains `want` as a substring. The usual claim when
	## the URL carries a generated id: `url_contains("/orders/")` accepts
	## any order page.
	url_contains : Page(AssertError(e)), Str -> Claim(AssertError(e))
	url_contains = |page, want| Claim.{
		run!: |t| expect_page_text_impl!(page, t, "to.have.url", want, Bool.True, Bool.False, Bool.False, |r| match r {
			Received(got) => "expected page url containing \"${want}\", got \"${got}\""
			_ => "expected page url containing \"${want}\""
		}),
	}

	not_url_contains : Page(AssertError(e)), Str -> Claim(AssertError(e))
	not_url_contains = |page, want| Claim.{
		run!: |t| expect_page_text_impl!(page, t, "to.have.url", want, Bool.True, Bool.False, Bool.True, |r| match r {
			Received(got) => "expected page url not containing \"${want}\", got \"${got}\""
			_ => "expected page url not containing \"${want}\""
		}),
	}

	## The page URL matches the regular expression, which may be found
	## anywhere in the URL: anchor with `^` and `$` to claim all of it.
	## The usual claim when the URL carries a generated id:
	## `url_matches("/orders/\\d+")` accepts any order page but not the
	## order index. An invalid pattern fails immediately with
	## `ExpectError`.
	url_matches : Page(AssertError(e)), Str -> Claim(AssertError(e))
	url_matches = |page, regex| Claim.{
		run!: |t| expect_page_regex_impl!(page, t, "to.have.url", regex, Bool.False, |r| match r {
			Received(got) => "expected page url matching /${regex}/, got \"${got}\""
			_ => "expected page url matching /${regex}/"
		}),
	}

	not_url_matches : Page(AssertError(e)), Str -> Claim(AssertError(e))
	not_url_matches = |page, regex| Claim.{
		run!: |t| expect_page_regex_impl!(page, t, "to.have.url", regex, Bool.True, |r| match r {
			Received(got) => "expected page url not matching /${regex}/, got \"${got}\""
			_ => "expected page url not matching /${regex}/"
		}),
	}
}

PlaywrightElement(err) := {
	page : Page(err),
	selector : Str,
	which : Which,
}.{
	# Playwright functions that take an Element first, forwarded so they stay methods (roc-lang/roc#12685).
	resolve = |el| Playwright.resolve(el)

	click! : Element([ClickError(Str), ..e]) => Try({}, [ClickError(Str), ..e])
	click! = |el| click_impl!(el.page, Playwright.resolve(el), Bool.True)

	fill! : Element([FillError(Str), ..e]), Str => Try({}, [FillError(Str), ..e])
	fill! = |el, value| fill_impl!(el.page, Playwright.resolve(el), value, Bool.True)

	hover! : Element([HoverError(Str), ..e]) => Try({}, [HoverError(Str), ..e])
	hover! = |el| hover_impl!(el.page, Playwright.resolve(el), Bool.True)

	check! : Element([CheckError(Str), DecodeError, EvaluateReturnedNull, EvaluateError(Str), ..e]) => Try({}, [CheckError(Str), DecodeError, EvaluateReturnedNull, EvaluateError(Str), ..e])
	check! = |el| set_checked_impl!(el.page, Playwright.resolve(el), Bool.True, Bool.True)

	uncheck! : Element([CheckError(Str), DecodeError, EvaluateReturnedNull, EvaluateError(Str), ..e]) => Try({}, [CheckError(Str), DecodeError, EvaluateReturnedNull, EvaluateError(Str), ..e])
	uncheck! = |el| set_checked_impl!(el.page, Playwright.resolve(el), Bool.False, Bool.True)

	text! : Element([TextContentNotFound, TextContentError(Str), DecodeError, ..e]) => Try(Str, [TextContentNotFound, TextContentError(Str), DecodeError, ..e])
	text! = |el| text_content_impl!(el.page, Playwright.resolve(el), Bool.True)

	value! : Element([InputValueError(Str), InputValueNotFound, UnexpectedStringResponse(Str), ..e]) => Try(Str, [InputValueError(Str), InputValueNotFound, UnexpectedStringResponse(Str), ..e])
	value! = |el| input_value_impl!(el.page, Playwright.resolve(el), Bool.True)

	attribute! : Element([AttributeNotFound, AttributeError(Str), DecodeError, ..e]), Str => Try(Str, [AttributeNotFound, AttributeError(Str), DecodeError, ..e])
	attribute! = |el, name| get_attribute_impl!(el.page, Playwright.resolve(el), name, Bool.True)

	is_visible! : Element([IsVisibleError(Str), IsVisibleNoResult, UnexpectedBoolResponse(Str), ..e]) => Try(Bool, [IsVisibleError(Str), IsVisibleNoResult, UnexpectedBoolResponse(Str), ..e])
	is_visible! = |el| is_visible_impl!(el.page, Playwright.resolve(el), Bool.True)

	wait_for! : Element([WaitForTimeout(Str), ..e]), WaitForState => Try({}, [WaitForTimeout(Str), ..e])
	wait_for! = |el, state| wait_for_impl!(el.page, Playwright.resolve(el), state, Bool.True)

	bounding_box! : Element([BoundingBoxError(Str), ElementNotFound, ElementNotVisible, WaitForTimeout(Str), ..e]) => Try(BoundingBox, [BoundingBoxError(Str), ElementNotFound, ElementNotVisible, WaitForTimeout(Str), ..e])
	bounding_box! = |el| bounding_box_impl!(el.page, Playwright.resolve(el), Bool.True)

	select_option! : Element([SelectOptionError(Str), ..e]), List(OptionMatch) => Try(List(Str), [SelectOptionError(Str), ..e])
	select_option! = |el, options| select_option_impl!(el.page, Playwright.resolve(el), options, Bool.True, Bool.False)

	select_option_with! : Element([SelectOptionError(Str), ..e]), List(OptionMatch), SelectOptions => Try(List(Str), [SelectOptionError(Str), ..e])
	select_option_with! = |el, options, { force }| select_option_impl!(el.page, Playwright.resolve(el), options, Bool.True, force)

	focus! : Element([FocusError(Str), ..e]) => Try({}, [FocusError(Str), ..e])
	focus! = |el| focus_impl!(el.page, Playwright.resolve(el), Bool.True)

	blur! : Element([BlurError(Str), ..e]) => Try({}, [BlurError(Str), ..e])
	blur! = |el| blur_impl!(el.page, Playwright.resolve(el), Bool.True)

	## The one descendant matching `selector`.
	find : Element(err), Str -> Element(err)
	find = |el, selector| Element.{ page: el.page, selector: "${Playwright.resolve(el)} >> ${selector}", which: Only }

	## Every descendant matching `selector`.
	find_all : Element(err), Str -> Elements(err)
	find_all = |el, selector| Elements.{ page: el.page, selector: "${Playwright.resolve(el)} >> ${selector}" }

	## Claims for [assert!]. Building one is pure and sends nothing to
	## the driver; asserting it goes through the driver's own `expect`
	## call, the same one every official Playwright client's assertions
	## use, which re-checks the page until the claim holds or the timeout
	## expires (the page's [Timeout], unless [assert_with!] overrides
	## it). A claim that never holds fails with
	## [AssertionFailed]; a selector matching more than one element is a
	## strict mode violation and fails immediately with [ExpectError].
	##
	## The `not_` variants re-check until the claim stops holding, so
	## they are how to wait for a value to change away. A missing element
	## fails them rather than passing vacuously: claim absence with
	## [is_hidden] instead.

	## The element's text is exactly `want`. Whitespace is normalized on
	## both sides before comparing, like Playwright's `toHaveText`.
	has_text : Element(AssertError(e)), Str -> Claim(AssertError(e))
	has_text = |el, want| Claim.{
		run!: |t| {
			sel = Playwright.resolve(el)
			expect_text_impl!(el.page, t, sel, "to.have.text", want, Bool.False, Bool.False, |r| match r {
				Received(got) => "${sel}: expected text \"${want}\", got \"${got}\""
				_ => "${sel}: expected text \"${want}\", but no element matched the selector"
			})
		},
	}

	not_has_text : Element(AssertError(e)), Str -> Claim(AssertError(e))
	not_has_text = |el, want| Claim.{
		run!: |t| {
			sel = Playwright.resolve(el)
			expect_text_impl!(el.page, t, sel, "to.have.text", want, Bool.False, Bool.True, |r| match r {
				Received(_) => "${sel}: expected text other than \"${want}\""
				_ => "${sel}: expected text other than \"${want}\", but no element matched the selector"
			})
		},
	}

	## The element's text contains `want` as a substring, after
	## normalizing whitespace, like Playwright's `toContainText`.
	contains_text : Element(AssertError(e)), Str -> Claim(AssertError(e))
	contains_text = |el, want| Claim.{
		run!: |t| {
			sel = Playwright.resolve(el)
			expect_text_impl!(el.page, t, sel, "to.have.text", want, Bool.True, Bool.False, |r| match r {
				Received(got) => "${sel}: expected text containing \"${want}\", got \"${got}\""
				_ => "${sel}: expected text containing \"${want}\", but no element matched the selector"
			})
		},
	}

	not_contains_text : Element(AssertError(e)), Str -> Claim(AssertError(e))
	not_contains_text = |el, want| Claim.{
		run!: |t| {
			sel = Playwright.resolve(el)
			expect_text_impl!(el.page, t, sel, "to.have.text", want, Bool.True, Bool.True, |r| match r {
				Received(got) => "${sel}: expected text not containing \"${want}\", got \"${got}\""
				_ => "${sel}: expected text not containing \"${want}\", but no element matched the selector"
			})
		},
	}

	## The element's text matches the regular expression, which may be
	## found anywhere in the text: anchor with `^` and `$` to claim all
	## of it. For genuinely dynamic content, like counters or generated
	## ids: `matches_text("Synced \\d+ seconds ago")`. Fixed text reads
	## better through [Element.has_text] or [Element.contains_text], which
	## take their argument literally.
	##
	## The text is matched raw, without the whitespace normalization
	## [Element.has_text] applies, like the quantified text claims. An
	## invalid pattern fails immediately with `ExpectError`.
	matches_text : Element(AssertError(e)), Str -> Claim(AssertError(e))
	matches_text = |el, regex| Claim.{
		run!: |t| {
			sel = Playwright.resolve(el)
			expect_regex_impl!(el.page, t, sel, "to.have.text", regex, Bool.False, |r| match r {
				Received(got) => "${sel}: expected text matching /${regex}/, got \"${got}\""
				_ => "${sel}: expected text matching /${regex}/, but no element matched the selector"
			})
		},
	}

	not_matches_text : Element(AssertError(e)), Str -> Claim(AssertError(e))
	not_matches_text = |el, regex| Claim.{
		run!: |t| {
			sel = Playwright.resolve(el)
			expect_regex_impl!(el.page, t, sel, "to.have.text", regex, Bool.True, |r| match r {
				Received(got) => "${sel}: expected text not matching /${regex}/, got \"${got}\""
				_ => "${sel}: expected text not matching /${regex}/, but no element matched the selector"
			})
		},
	}

	has_value : Element(AssertError(e)), Str -> Claim(AssertError(e))
	has_value = |el, want| Claim.{
		run!: |t| {
			sel = Playwright.resolve(el)
			expect_value_impl!(el.page, t, sel, want, Bool.False, |r| match r {
				Received(got) => "${sel}: expected value \"${want}\", got \"${got}\""
				_ => "${sel}: expected value \"${want}\", but no element matched the selector"
			})
		},
	}

	not_has_value : Element(AssertError(e)), Str -> Claim(AssertError(e))
	not_has_value = |el, want| Claim.{
		run!: |t| {
			sel = Playwright.resolve(el)
			expect_value_impl!(el.page, t, sel, want, Bool.True, |r| match r {
				Received(_) => "${sel}: expected value other than \"${want}\""
				_ => "${sel}: expected value other than \"${want}\", but no element matched the selector"
			})
		},
	}

	has_attribute : Element(AssertError(e)), Str, Str -> Claim(AssertError(e))
	has_attribute = |el, name, want| Claim.{
		run!: |t| {
			sel = Playwright.resolve(el)
			expect_attribute_impl!(el.page, t, sel, name, want, Bool.False, |r| match r {
				Received(got) => "${sel}: expected ${name}=\"${want}\", got \"${got}\""
				NullReceived => "${sel}: expected ${name}=\"${want}\", but the element has no ${name} attribute"
				NoElement => "${sel}: expected ${name}=\"${want}\", but no element matched the selector"
			})
		},
	}

	not_has_attribute : Element(AssertError(e)), Str, Str -> Claim(AssertError(e))
	not_has_attribute = |el, name, want| Claim.{
		run!: |t| {
			sel = Playwright.resolve(el)
			expect_attribute_impl!(el.page, t, sel, name, want, Bool.True, |r| match r {
				Received(_) => "${sel}: expected ${name} other than \"${want}\""
				NullReceived => "${sel}: expected ${name} other than \"${want}\""
				NoElement => "${sel}: expected ${name} other than \"${want}\", but no element matched the selector"
			})
		},
	}

	## The element's class list contains `want`, as a whole class name
	## rather than a substring, so `has_class("active")` does not match
	## `class="inactive"`. Other classes on the element are fine. `want`
	## may name several classes separated by whitespace, and then all of
	## them must be present, in any order, like Playwright's
	## `toContainClass`.
	has_class : Element(AssertError(e)), Str -> Claim(AssertError(e))
	has_class = |el, want| Claim.{
		run!: |t| {
			sel = Playwright.resolve(el)
			expect_text_impl!(el.page, t, sel, "to.contain.class", want, Bool.False, Bool.False, |r| match r {
				Received(got) => "${sel}: expected class \"${want}\", got class list \"${got}\""
				_ => "${sel}: expected class \"${want}\", but no element matched the selector"
			})
		},
	}

	not_has_class : Element(AssertError(e)), Str -> Claim(AssertError(e))
	not_has_class = |el, want| Claim.{
		run!: |t| {
			sel = Playwright.resolve(el)
			expect_text_impl!(el.page, t, sel, "to.contain.class", want, Bool.False, Bool.True, |r| match r {
				Received(got) => "${sel}: expected class list without \"${want}\", got class list \"${got}\""
				_ => "${sel}: expected class list without \"${want}\", but no element matched the selector"
			})
		},
	}

	is_visible : Element(AssertError(e)) -> Claim(AssertError(e))
	is_visible = |el| Claim.{
		run!: |t| {
			sel = Playwright.resolve(el)
			expect_state_impl!(el.page, t, sel, "to.be.visible", Bool.False, |r| match r {
				Received(got) => "${sel}: expected to be visible, but it is ${got}"
				_ => "${sel}: expected to be visible, but no element matched the selector"
			})
		},
	}

	## Holds when the element is not visible, including when nothing
	## matches the selector at all, like Playwright's `toBeHidden`.
	is_hidden : Element(AssertError(e)) -> Claim(AssertError(e))
	is_hidden = |el| Claim.{
		run!: |t| {
			sel = Playwright.resolve(el)
			expect_state_impl!(el.page, t, sel, "to.be.hidden", Bool.False, |r| match r {
				Received(got) => "${sel}: expected to be hidden, but it is ${got}"
				_ => "${sel}: expected to be hidden"
			})
		},
	}

	## The element exists in the DOM, visible or not, like Playwright's
	## `toBeAttached`. [Element.is_visible] makes the stronger claim.
	exists : Element(AssertError(e)) -> Claim(AssertError(e))
	exists = |el| Claim.{
		run!: |t| {
			sel = Playwright.resolve(el)
			expect_state_impl!(el.page, t, sel, "to.be.attached", Bool.False, |_r|
				"${sel}: expected a matching element, but none exists")
		},
	}

	## No element matches the selector at all. The strictest absence
	## claim: [Element.is_hidden] also passes on an element that is
	## present but invisible, this one does not. Like every single-element
	## claim, a selector matching more than one element is a strict mode
	## violation and fails with `ExpectError` rather than `AssertionFailed`.
	not_exists : Element(AssertError(e)) -> Claim(AssertError(e))
	not_exists = |el| Claim.{
		run!: |t| {
			sel = Playwright.resolve(el)
			expect_state_impl!(el.page, t, sel, "to.be.detached", Bool.False, |_r|
				"${sel}: expected no matching element, but one exists")
		},
	}

	## The element has no content: an empty value for an input or
	## textarea, no text (after trimming whitespace) for anything else,
	## like Playwright's `toBeEmpty`.
	is_empty : Element(AssertError(e)) -> Claim(AssertError(e))
	is_empty = |el| Claim.{
		run!: |t| {
			sel = Playwright.resolve(el)
			expect_state_impl!(el.page, t, sel, "to.be.empty", Bool.False, |r| match r {
				Received(_) => "${sel}: expected to be empty, but it has content"
				_ => "${sel}: expected to be empty, but no element matched the selector"
			})
		},
	}

	is_not_empty : Element(AssertError(e)) -> Claim(AssertError(e))
	is_not_empty = |el| Claim.{
		run!: |t| {
			sel = Playwright.resolve(el)
			expect_state_impl!(el.page, t, sel, "to.be.empty", Bool.True, |r| match r {
				Received(_) => "${sel}: expected content, but it is empty"
				_ => "${sel}: expected content, but no element matched the selector"
			})
		},
	}

	## The checkbox or radio button is checked. Fails with `ExpectError`
	## on an element that is neither.
	is_checked : Element(AssertError(e)) -> Claim(AssertError(e))
	is_checked = |el| Claim.{
		run!: |t| {
			sel = Playwright.resolve(el)
			expect_checked_impl!(el.page, t, sel, Bool.True, |r| match r {
				Received(got) => "${sel}: expected to be checked, but it is ${got}"
				_ => "${sel}: expected to be checked, but no element matched the selector"
			})
		},
	}

	is_unchecked : Element(AssertError(e)) -> Claim(AssertError(e))
	is_unchecked = |el| Claim.{
		run!: |t| {
			sel = Playwright.resolve(el)
			expect_checked_impl!(el.page, t, sel, Bool.False, |r| match r {
				Received(got) => "${sel}: expected to be unchecked, but it is ${got}"
				_ => "${sel}: expected to be unchecked, but no element matched the selector"
			})
		},
	}

	is_enabled : Element(AssertError(e)) -> Claim(AssertError(e))
	is_enabled = |el| Claim.{
		run!: |t| {
			sel = Playwright.resolve(el)
			expect_state_impl!(el.page, t, sel, "to.be.enabled", Bool.False, |r| match r {
				Received(got) => "${sel}: expected to be enabled, but it is ${got}"
				_ => "${sel}: expected to be enabled, but no element matched the selector"
			})
		},
	}

	is_disabled : Element(AssertError(e)) -> Claim(AssertError(e))
	is_disabled = |el| Claim.{
		run!: |t| {
			sel = Playwright.resolve(el)
			expect_state_impl!(el.page, t, sel, "to.be.disabled", Bool.False, |r| match r {
				Received(got) => "${sel}: expected to be disabled, but it is ${got}"
				_ => "${sel}: expected to be disabled, but no element matched the selector"
			})
		},
	}

	## The element has focus, like Playwright's `toBeFocused`.
	is_focused : Element(AssertError(e)) -> Claim(AssertError(e))
	is_focused = |el| Claim.{
		run!: |t| {
			sel = Playwright.resolve(el)
			expect_state_impl!(el.page, t, sel, "to.be.focused", Bool.False, |r| match r {
				Received(got) => "${sel}: expected to be focused, but it is ${got}"
				_ => "${sel}: expected to be focused, but no element matched the selector"
			})
		},
	}

	## The element does not have focus. A missing element fails this claim,
	## like the other `not_` claims.
	is_not_focused : Element(AssertError(e)) -> Claim(AssertError(e))
	is_not_focused = |el| Claim.{
		run!: |t| {
			sel = Playwright.resolve(el)
			expect_state_impl!(el.page, t, sel, "to.be.focused", Bool.True, |r| match r {
				Received(got) => "${sel}: expected not to be focused, but it is ${got}"
				_ => "${sel}: expected not to be focused, but no element matched the selector"
			})
		},
	}
}

PlaywrightClock(err) := {
	page : Page(err),
}.{
	## Install the fake clock, starting at the current time: Playwright's
	## `clock.install()`. It replaces `Date`, `setTimeout`, `setInterval`,
	## `requestAnimationFrame`, `performance.now()` and the other timer APIs
	## in every page of the context. Install it before the page loads
	## (before [Page.navigate!]) so the page's code sees the fake timers from
	## the start. The clock then keeps advancing with real time. [pause_at!]
	## pauses it, so that it advances only with [run_for!] and
	## [fast_forward!], which gives a test exact times.
	install! : Clock([ClockError(Str), ..e]) => Try({}, [ClockError(Str), ..e])
	install! = |clock| clock_command!(clock, "clockInstall", {})

	## [install!], starting at `time`, a [ClockTime]: Playwright's
	## `clock.install({ time })`.
	##
	## ```
	## clock.install_at!("2024-02-02T08:00:00Z")?
	## ```
	install_at! : Clock([ClockError(Str), ..e]), ClockTime => Try({}, [ClockError(Str), ..e])
	install_at! = |clock, time| clock_time_command!(clock, "clockInstall", time)

	## Move the clock forward by a length of time, firing each due timer at
	## most once, as when a laptop wakes from sleep: Playwright's
	## `clock.fastForward()`. The length of time is anything with a
	## `to_millis` method, like the `Duration` of basic-cli:
	##
	## ```
	## clock.fast_forward!(Duration.seconds(10))?
	## ```
	##
	## Playwright's clock keeps it in a signed 32-bit number of milliseconds,
	## so more than 24.8 days is a `ClockError`.
	fast_forward! : Clock([ClockError(Str), ..e]), span => Try({}, [ClockError(Str), ..e]) where [span.to_millis : span -> U64]
	fast_forward! = |clock, span|
		match span.to_millis().to_i32_try() {
			Ok(millis) => clock_command!(clock, "clockFastForward", { ticksNumber: millis })
			Err(OutOfRange) => Err(ClockError("The clock can be moved forward by 24.8 days at most."))
		}

	## Advance the clock by a length of time, firing every timer due on the
	## way, in order and as often as it repeats: Playwright's
	## `clock.runFor()`. The length of time is anything with a `to_millis`
	## method, as for [fast_forward!].
	##
	## ```
	## clock.run_for!(Duration.seconds(5))?
	## ```
	run_for! : Clock([ClockError(Str), ..e]), span => Try({}, [ClockError(Str), ..e]) where [span.to_millis : span -> U64]
	run_for! = |clock, span| clock_command!(clock, "clockRunFor", { ticksNumber: span.to_millis() })

	## Move the clock to `time`, firing the timers due before it, and pause:
	## no timer fires until [run_for!], [fast_forward!] or [resume!].
	## Playwright's `clock.pauseAt()`. A `time` the clock has already passed
	## is a `ClockError`.
	##
	## ```
	## clock.pause_at!("2024-02-02T10:00:00Z")?
	## ```
	pause_at! : Clock([ClockError(Str), ..e]), ClockTime => Try({}, [ClockError(Str), ..e])
	pause_at! = |clock, time| clock_time_command!(clock, "clockPauseAt", time)

	## Resume a paused clock, so it advances with real time again:
	## Playwright's `clock.resume()`.
	resume! : Clock([ClockError(Str), ..e]) => Try({}, [ClockError(Str), ..e])
	resume! = |clock| clock_command!(clock, "clockResume", {})

	## Make `Date.now()` and `new Date()` always return `time`, while timers
	## keep running: Playwright's `clock.setFixedTime()`. Needs no
	## [install!].
	##
	## ```
	## clock.set_fixed_time!("2024-02-02T10:00:00Z")?
	## ```
	set_fixed_time! : Clock([ClockError(Str), ..e]), ClockTime => Try({}, [ClockError(Str), ..e])
	set_fixed_time! = |clock, time| clock_time_command!(clock, "clockSetFixedTime", time)

	## Set the wall-clock time to `time` without firing any timer, as when
	## the user changes the system clock: Playwright's
	## `clock.setSystemTime()`.
	##
	## ```
	## clock.set_system_time!(EpochMillis(1_893_456_000_000))?
	## ```
	set_system_time! : Clock([ClockError(Str), ..e]), ClockTime => Try({}, [ClockError(Str), ..e])
	set_system_time! = |clock, time| clock_time_command!(clock, "clockSetSystemTime", time)
}

PlaywrightWebStorage(err) := {
	page : Page(err),
	kind : [Local, Session],
}.{
	## The value stored under `name`, or `StorageItemNotFound`:
	## Playwright's `getItem`.
	##
	## ```
	## theme = page.local_storage().get_item!("theme")?
	## ```
	get_item! : WebStorage([WebStorageError(Str), StorageItemNotFound, UnexpectedStringResponse(Str), ..e]), Str => Try(Str, [WebStorageError(Str), StorageItemNotFound, UnexpectedStringResponse(Str), ..e])
	get_item! = |storage, name| {
		page = storage.page
		params = { kind: storage_kind_str(storage.kind), name }
		msg = encode_request(msg_id, page.page_guid, "webStorageGetItem", params, NoDeadline)
		exec_string_command!(page, msg, |m| WebStorageError(m), StorageItemNotFound)
	}

	## Every item in the storage, in the browser's order: Playwright's
	## `items`.
	##
	## ```
	## items = page.session_storage().items!()?
	## # [{ name: "step", value: "2" }]
	## ```
	items! : WebStorage([WebStorageError(Str), ..e]) => Try(List(StorageItem), [WebStorageError(Str), ..e])
	items! = |storage| {
		page = storage.page
		params = { kind: storage_kind_str(storage.kind) }
		msg = encode_request(msg_id, page.page_guid, "webStorageItems", params, NoDeadline)
		link = send_to_page!(page, msg)?
		read_until_id!(link, msg_id, |bytes| decode_storage_items(bytes))
	}

	## Store `value` under `name`, replacing what was there: Playwright's
	## `setItem`.
	##
	## ```
	## page.local_storage().set_item!("theme", "dark")?
	## ```
	set_item! : WebStorage([WebStorageError(Str), ..e]), Str, Str => Try({}, [WebStorageError(Str), ..e])
	set_item! = |storage, name, value| {
		page = storage.page
		params = { kind: storage_kind_str(storage.kind), name, value }
		msg = encode_request(msg_id, page.page_guid, "webStorageSetItem", params, NoDeadline)
		exec_command!(page, msg, |m| WebStorageError(m))
	}

	## Remove the item stored under `name`, if any: Playwright's
	## `removeItem`.
	##
	## ```
	## page.local_storage().remove_item!("theme")?
	## ```
	remove_item! : WebStorage([WebStorageError(Str), ..e]), Str => Try({}, [WebStorageError(Str), ..e])
	remove_item! = |storage, name| {
		page = storage.page
		params = { kind: storage_kind_str(storage.kind), name }
		msg = encode_request(msg_id, page.page_guid, "webStorageRemoveItem", params, NoDeadline)
		exec_command!(page, msg, |m| WebStorageError(m))
	}

	## Remove every item: Playwright's `clear`.
	##
	## ```
	## page.session_storage().clear!()?
	## ```
	clear! : WebStorage([WebStorageError(Str), ..e]) => Try({}, [WebStorageError(Str), ..e])
	clear! = |storage| {
		page = storage.page
		params = { kind: storage_kind_str(storage.kind) }
		msg = encode_request(msg_id, page.page_guid, "webStorageClear", params, NoDeadline)
		exec_command!(page, msg, |m| WebStorageError(m))
	}
}

PlaywrightElements(err) := {
	page : Page(err),
	selector : Str,
}.{
	# Playwright functions that take an Elements first, forwarded so they stay methods (roc-lang/roc#12685).
	filtered_any = |els, filter, want| Playwright.filtered_any(els, filter, want)
	filtered_none = |els, filter, want| Playwright.filtered_none(els, filter, want)
	filtered_all = |els, counter_filter, want| Playwright.filtered_all(els, counter_filter, want)
	value_claim = |els, quantifier, want, ok| Playwright.value_claim(els, quantifier, want, ok)
	attr_claim = |els, quantifier, name, want, ok| Playwright.attr_claim(els, quantifier, name, want, ok)
	collect! = |els, i, n, acc, read!| Playwright.collect!(els, i, n, acc, read!)

	count! : Elements([QueryCountError(Str), QueryCountNoResult, UnexpectedIntResponse(Str), ..e]) => Try(U64, [QueryCountError(Str), QueryCountNoResult, UnexpectedIntResponse(Str), ..e])
	count! = |els| Playwright.query_count!(els.page, els.selector)

	## The text of every match, in document order. One round trip for the
	## count plus one per element, so prefer [Elements.has_count]
	## when you only care how many there are.
	texts! : Elements([TextContentNotFound, TextContentError(Str), DecodeError, QueryCountError(Str), QueryCountNoResult, UnexpectedIntResponse(Str), ..e]) => Try(List(Str), [TextContentNotFound, TextContentError(Str), DecodeError, QueryCountError(Str), QueryCountNoResult, UnexpectedIntResponse(Str), ..e])
	texts! = |els| {
		n = els.count!()?
		Playwright.collect!(els, 0, n, [], |el| el.text!())
	}

	## The `i`th match, counting from 0. Negative counts from the end.
	nth : Elements(err), I64 -> Element(err)
	nth = |els, i| Element.{ page: els.page, selector: els.selector, which: Nth(i) }

	first : Elements(err) -> Element(err)
	first = |els| els.nth(0)

	last : Elements(err) -> Element(err)
	last = |els| els.nth(-1)

	## Claims about the collection as a whole, for [assert!]. These go
	## through the driver's `expect` call and re-check the page until
	## they hold or the timeout expires (the page's [Timeout], unless
	## [assert_with!] overrides it), like the claims on [Element].

	has_count : Elements(AssertError(e)), U64 -> Claim(AssertError(e))
	has_count = |els, want| Claim.{
		run!: |t| expect_count_impl!(els.page, t, els.selector, want, Bool.False, |r| match r {
			Received(got) => "${els.selector}: expected ${want.to_str()} matches, got ${got}"
			_ => "${els.selector}: expected ${want.to_str()} matches"
		}),
	}

	is_empty : Elements(AssertError(e)) -> Claim(AssertError(e))
	is_empty = |els| els.has_count(0)

	is_not_empty : Elements(AssertError(e)) -> Claim(AssertError(e))
	is_not_empty = |els| Claim.{
		run!: |t| expect_count_impl!(els.page, t, els.selector, 0, Bool.True, |_r|
			"${els.selector}: expected at least one match, got none"),
	}

	## Exactly these texts, in document order, each after normalizing
	## whitespace. The count must match too, so this subsumes
	## [Elements.has_count]. Playwright's `toHaveText` with an array
	## argument means the same thing.
	has_texts : Elements(AssertError(e)), List(Str) -> Claim(AssertError(e))
	has_texts = |els, want| Claim.{
		run!: |t| {
			want_str = Str.inspect(want)
			expect_texts_impl!(els.page, t, els.selector, want, |r| match r {
				Received(got) => "${els.selector}: expected texts ${want_str}, got ${got}"
				_ => "${els.selector}: expected texts ${want_str}"
			})
		},
	}

	## Quantified claims: the same per-element expectations as on
	## [Element], applied across every match (`all_`), at least one
	## (`any_`), or none of them (`none_`). Playwright has no quantified
	## assertions, so these are this package's own addition.
	##
	## The text and visibility families run as retried count claims on
	## the selector composed with a filter engine, upstream's own idiom
	## for quantifiers, so they re-check the page like every other
	## driver-backed claim. Text is matched raw, without normalizing
	## whitespace, unlike [Element.has_text]. The value and attribute
	## families read live DOM properties no selector engine can see, so
	## they stay one-shot: the claim is judged against the matches as
	## they are at call time, and the page should be settled first, e.g.
	## by asserting [Elements.has_count] before one of them.
	##
	## An empty set fails `all_` and `any_` claims rather than passing
	## vacuously: the usual reason a set is empty is a selector typo, and
	## silently passing is the worst thing a test can do. `none_` claims
	## pass on an empty set, because nothing matching is the strongest
	## form of the claimed absence. Pair one with [Elements.is_not_empty]
	## when the matches must exist too. The non-vacuity makes `all_` two
	## sequential retried checks, so a claim that never holds can take up
	## to two timeouts to fail.

	all_has_text : Elements(AssertError(e)), Str -> Claim(AssertError(e))
	all_has_text = |els, want| Playwright.filtered_all(els, "internal:has-not-text=/^${regex_escape(want)}$/", "to have text \"${want}\"")

	any_has_text : Elements(AssertError(e)), Str -> Claim(AssertError(e))
	any_has_text = |els, want| Playwright.filtered_any(els, "internal:has-text=/^${regex_escape(want)}$/", "to have text \"${want}\"")

	none_has_text : Elements(AssertError(e)), Str -> Claim(AssertError(e))
	none_has_text = |els, want| Playwright.filtered_none(els, "internal:has-text=/^${regex_escape(want)}$/", "to have text \"${want}\"")

	all_contains_text : Elements(AssertError(e)), Str -> Claim(AssertError(e))
	all_contains_text = |els, want| Playwright.filtered_all(els, "internal:has-not-text=/${regex_escape(want)}/", "to have text containing \"${want}\"")

	any_contains_text : Elements(AssertError(e)), Str -> Claim(AssertError(e))
	any_contains_text = |els, want| Playwright.filtered_any(els, "internal:has-text=/${regex_escape(want)}/", "to have text containing \"${want}\"")

	none_contains_text : Elements(AssertError(e)), Str -> Claim(AssertError(e))
	none_contains_text = |els, want| Playwright.filtered_none(els, "internal:has-text=/${regex_escape(want)}/", "to have text containing \"${want}\"")

	all_has_value : Elements(ValueAssertError(e)), Str -> Claim(ValueAssertError(e))
	all_has_value = |els, want| Playwright.value_claim(els, All, "to have value \"${want}\"", |v| v == want)

	any_has_value : Elements(ValueAssertError(e)), Str -> Claim(ValueAssertError(e))
	any_has_value = |els, want| Playwright.value_claim(els, Any, "to have value \"${want}\"", |v| v == want)

	none_has_value : Elements(ValueAssertError(e)), Str -> Claim(ValueAssertError(e))
	none_has_value = |els, want| Playwright.value_claim(els, None, "to have value \"${want}\"", |v| v == want)

	all_has_attribute : Elements(AttrAssertError(e)), Str, Str -> Claim(AttrAssertError(e))
	all_has_attribute = |els, name, want| Playwright.attr_claim(els, All, name, "to have ${name}=\"${want}\"", |v| v == want)

	any_has_attribute : Elements(AttrAssertError(e)), Str, Str -> Claim(AttrAssertError(e))
	any_has_attribute = |els, name, want| Playwright.attr_claim(els, Any, name, "to have ${name}=\"${want}\"", |v| v == want)

	none_has_attribute : Elements(AttrAssertError(e)), Str, Str -> Claim(AttrAssertError(e))
	none_has_attribute = |els, name, want| Playwright.attr_claim(els, None, name, "to have ${name}=\"${want}\"", |v| v == want)

	all_visible : Elements(AssertError(e)) -> Claim(AssertError(e))
	all_visible = |els| Playwright.filtered_all(els, "visible=false", "to be visible")

	any_visible : Elements(AssertError(e)) -> Claim(AssertError(e))
	any_visible = |els| Playwright.filtered_any(els, "visible=true", "to be visible")

	none_visible : Elements(AssertError(e)) -> Claim(AssertError(e))
	none_visible = |els| Playwright.filtered_none(els, "visible=true", "to be visible")

	all_hidden : Elements(AssertError(e)) -> Claim(AssertError(e))
	all_hidden = |els| Playwright.filtered_all(els, "visible=true", "to be hidden")

	any_hidden : Elements(AssertError(e)) -> Claim(AssertError(e))
	any_hidden = |els| Playwright.filtered_any(els, "visible=false", "to be hidden")

	none_hidden : Elements(AssertError(e)) -> Claim(AssertError(e))
	none_hidden = |els| Playwright.filtered_none(els, "visible=false", "to be hidden")
}

PlaywrightClaim(err) := {
	run! : AssertTimeout => Try({}, err),
}.{
	# Playwright functions that take a Claim first, forwarded so they stay methods (roc-lang/roc#12685).
	assert! = |claim| Playwright.assert!(claim)
	assert_with! = |claim, options| Playwright.assert_with!(claim, options)
}

# Optional fields are `Try(x, [Missing])`: the builtin JSON parser decodes an
# absent field as `Err(Missing)` and ignores fields not in the target record.
ResponseMessage : {
	id : Try(U64, [Missing]),
	guid : Try(Str, [Missing]),
	method : Try(Str, [Missing]),
	result : Try(ResponseResult, [Missing]),
	error : Try(ResponseError, [Missing]),
}

IdCheckMessage : {
	id : Try(U64, [Missing]),
}

ResponseResult : {
	response : Try(ResponseRef, [Missing]),
	value : Try(SerializedStringValue, [Missing]),
}

SerializedStringValue : {
	s : Str,
}

PlainStringResponseMessage : {
	id : Try(U64, [Missing]),
	result : Try(PlainStringResult, [Missing]),
	error : Try(ResponseError, [Missing]),
}

PlainStringResult : {
	value : Try(Str, [Missing]),
}

BoolResponseMessage : {
	id : Try(U64, [Missing]),
	result : Try(BoolResult, [Missing]),
	error : Try(ResponseError, [Missing]),
}

BoolResult : {
	value : Bool,
}

IntResponseMessage : {
	id : Try(U64, [Missing]),
	result : Try(IntResult, [Missing]),
	error : Try(ResponseError, [Missing]),
}

IntResult : {
	value : U64,
}

# The wire shape of a null/undefined result: {"result": {"value": {"v": "null"}}}.
# Both fields are required so that only this shape decodes - it is the last
# decoder in decode_nullable_string_value's cascade before DecodeError.
NullValueResponseMessage : {
	id : Try(U64, [Missing]),
	result : NullValueResult,
}

NullValueResult : {
	value : SerializedUndefined,
}

ResponseRef : {
	guid : Str,
}

ResponseError : {
	error : ErrorDetails,
}

ErrorDetails : {
	message : Str,
}

CreateMessage : {
	guid : Str,
	method : Str,
	params : CreateParams,
}

CreateParams : {
	type : Str,
	guid : Str,
}

BrowserTypeCreateMessage : {
	method : Try(Str, [Missing]),
	params : Try(BrowserTypeCreateParams, [Missing]),
}

BrowserTypeCreateParams : {
	type : Try(Str, [Missing]),
	guid : Try(Str, [Missing]),
	initializer : Try(BrowserTypeInitializer, [Missing]),
}

BrowserTypeInitializer : {
	name : Try(Str, [Missing]),
}

BoundingBoxResponseMessage : {
	id : Try(U64, [Missing]),
	result : Try(BoundingBoxResult, [Missing]),
	error : Try(ResponseError, [Missing]),
}

BoundingBoxResult : {
	value : Try(BoundingBoxValue, [Missing]),
}

BoundingBoxValue : {
	x : F64,
	y : F64,
	width : F64,
	height : F64,
}

ElementHandleResponseMessage : {
	id : Try(U64, [Missing]),
	result : Try(ElementHandleResult, [Missing]),
	error : Try(ResponseError, [Missing]),
}

ElementHandleResult : {
	element : Try(ResponseRef, [Missing]),
}

# The wire shape of a failed expect call: an error response with the details
# beside it. A successful expect is a plain empty-result response, so only
# the error side needs fields.
ExpectResponseMessage : {
	id : Try(U64, [Missing]),
	error : Try(ResponseError, [Missing]),
	errorDetails : Try(ExpectErrorDetails, [Missing]),
}

ExpectErrorDetails : {
	timedOut : Try(Bool, [Missing]),
	customErrorMessage : Try(Str, [Missing]),
}

# One shape per serialized form of `errorDetails.received.value`, every field
# required so that exactly the matching form decodes (see expect_received):
# {"s"} strings and state words, {"n"} counts, {"b"} booleans,
# {"v"} null/undefined, {"a"} text lists.
ExpectReceivedStr : { errorDetails : { received : { value : { s : Str } } } }

ExpectReceivedInt : { errorDetails : { received : { value : { n : U64 } } } }

ExpectReceivedBool : { errorDetails : { received : { value : { b : Bool } } } }

ExpectReceivedNull : { errorDetails : { received : { value : { v : Str } } } }

ExpectReceivedTexts : { errorDetails : { received : { value : { a : List({ s : Str }) } } } }

InitializeParams : {
	sdkLanguage : Str,
}

LaunchParams : {
	headless : Bool,
	args : List(Str),
}

LaunchChannelParams : {
	headless : Bool,
	args : List(Str),
	channel : Str,
}

GotoParams : {
	url : Str,
}

GotoWithWaitUntilParams : {
	url : Str,
	waitUntil : Str,
}

SelectorParams : {
	selector : Str,
	strict : Bool,
}

WaitForSelectorParams : {
	selector : Str,
	state : Str,
	strict : Bool,
}

FillParams : {
	selector : Str,
	value : Str,
	strict : Bool,
}

SelectOptionParams : {
	selector : Str,
	strict : Bool,
	force : Bool,
	options : List(SelectOptionEntry),
}

# One option as selectOption takes it. The encoder leaves a `Missing` field
# out, so each entry carries the one field of its kind.
SelectOptionEntry : {
	valueOrLabel : Try(Str, [Missing]),
	value : Try(Str, [Missing]),
	label : Try(Str, [Missing]),
	index : Try(U64, [Missing]),
}

SelectOptionResponse : {
	result : Try({ values : List(Str) }, [Missing]),
	error : Try(ResponseError, [Missing]),
}

StorageItemsResponse : {
	result : Try({ items : List({ name : Str, value : Str }) }, [Missing]),
	error : Try(ResponseError, [Missing]),
}

PressSequentiallyParams : {
	selector : Str,
	text : Str,
}

SelectorOnlyParams : {
	selector : Str,
}

# For the selector-only protocol methods that accept a strictness flag
# (isVisible, querySelector). queryCount does not, and stays on
# SelectorOnlyParams.
StrictSelectorParams : {
	selector : Str,
	strict : Bool,
}

GetAttributeParams : {
	selector : Str,
	name : Str,
	strict : Bool,
}

# The expect message comes in a few structurally different shapes because the
# driver's validator rejects null fields: which of expectedText,
# expressionArg, expectedNumber and expectedValue are present depends on the
# expression, so each combination is its own message type.

ExpectedTextParam : {
	string : Str,
	matchSubstring : Bool,
	normalizeWhiteSpace : Bool,
}

ExpectedRegexParam : {
	regexSource : Str,
	regexFlags : Str,
}

ExpectRegexParams : {
	selector : Str,
	expression : Str,
	expectedText : List(ExpectedRegexParam),
	isNot : Bool,
}

ExpectPageRegexParams : {
	expression : Str,
	expectedText : List(ExpectedRegexParam),
	isNot : Bool,
}

ExpectTextParams : {
	selector : Str,
	expression : Str,
	expectedText : List(ExpectedTextParam),
	isNot : Bool,
}

ExpectAttributeParams : {
	selector : Str,
	expression : Str,
	expressionArg : Str,
	expectedText : List(ExpectedTextParam),
	isNot : Bool,
}

ExpectStateParams : {
	selector : Str,
	expression : Str,
	isNot : Bool,
}

ExpectCheckedParams : {
	selector : Str,
	expression : Str,
	expectedValue : ExpectCheckedValue,
	isNot : Bool,
}

# The wire form of the serialized argument {checked: Bool}.
ExpectCheckedValue : {
	value : { o : List({ k : Str, v : { b : Bool } }) },
	handles : List({}),
}

ExpectCountParams : {
	selector : Str,
	expression : Str,
	expectedNumber : U64,
	isNot : Bool,
}

ExpectPageTextParams : {
	expression : Str,
	expectedText : List(ExpectedTextParam),
	isNot : Bool,
}

MouseMoveParams : {
	x : F64,
	y : F64,
	steps : U64,
}

MouseButtonParams : {
	button : Str,
	clickCount : U64,
}

TouchTapParams : {
	x : F64,
	y : F64,
}

EvaluateParams : {
	expression : Str,
	isFunction : Bool,
	arg : EvaluateArg,
}

EvaluateArg : {
	value : SerializedUndefined,
	handles : List({}),
}

SerializedUndefined : {
	v : Str,
}

NewContextParams : {
	hasTouch : Bool,
	permissions : List(Str),
}

KeyPressParams : {
	selector : Str,
	key : Str,
}

KeyboardKeyParams : {
	key : Str,
}

KeyboardTypeParams : {
	text : Str,
}

CdpSessionParams : {
	page : ResponseRef,
}

## A CDP command, sent through a CDPSession's `send`.
CdpSend(params) : {
	method : Str,
	params : params,
}

CdpAuthenticatorOptions : {
	protocol : Str,
	transport : Str,
	hasResidentKey : Bool,
	hasUserVerification : Bool,
	isUserVerified : Bool,
	automaticPresenceSimulation : Bool,
}

CdpAddedAuthenticator : {
	result : { result : { authenticatorId : Str } },
}

CdpCredentials : {
	result : { result : { credentials : List(CdpCredential) } },
}

CdpCredential : {
	credentialId : Str,
	isResidentCredential : Bool,
	rpId : Try(Str, [Missing]),
	userHandle : Try(Str, [Missing]),
	signCount : U32,
}

CdpErrorCheck : {
	error : Try(ResponseError, [Missing]),
}

## The result of a CDP reply, read by `decode`, or the driver's error.
cdp_result : List(U8), (List(U8) -> Try(a, [DecodeError])) -> Try(a, [VirtualAuthenticatorFailed(Str)])
cdp_result = |bytes, decode| {
	check : Try(CdpErrorCheck, [DecodeError])
	check = decode_json(bytes)
	match check {
		Ok({ error: Ok(failure) }) => Err(VirtualAuthenticatorFailed(failure.error.message))
		_ => decode(bytes).map_err(|_| VirtualAuthenticatorFailed(raw_message(bytes)))
	}
}

CdpScrollGestureSendParams : {
	method : Str,
	params : CdpScrollGestureParams,
}

CdpScrollGestureParams : {
	x : F64,
	y : F64,
	yDistance : F64,
	xDistance : F64,
}

CdpSwipeGestureSendParams : {
	method : Str,
	params : CdpSwipeGestureParams,
}

CdpSwipeGestureParams : {
	x : F64,
	y : F64,
	yDistance : F64,
	xDistance : F64,
	gestureSourceType : Str,
	preventFling : Bool,
}

key_to_str : Playwright.Key -> Str
key_to_str = |key| match key {
	Escape => "Escape"
	Enter => "Enter"
	Tab => "Tab"
	Backspace => "Backspace"
	Delete => "Delete"
	Insert => "Insert"
	Space => "Space"
	ArrowUp => "ArrowUp"
	ArrowDown => "ArrowDown"
	ArrowLeft => "ArrowLeft"
	ArrowRight => "ArrowRight"
	Home => "Home"
	End => "End"
	PageUp => "PageUp"
	PageDown => "PageDown"
	F1 => "F1"
	F2 => "F2"
	F3 => "F3"
	F4 => "F4"
	F5 => "F5"
	F6 => "F6"
	F7 => "F7"
	F8 => "F8"
	F9 => "F9"
	F10 => "F10"
	F11 => "F11"
	F12 => "F12"
	Shift => "Shift"
	Control => "Control"
	Alt => "Alt"
	Meta => "Meta"
	ControlOrMeta => "ControlOrMeta"
	KeyA => "KeyA"
	KeyB => "KeyB"
	KeyC => "KeyC"
	KeyD => "KeyD"
	KeyE => "KeyE"
	KeyF => "KeyF"
	KeyG => "KeyG"
	KeyH => "KeyH"
	KeyI => "KeyI"
	KeyJ => "KeyJ"
	KeyK => "KeyK"
	KeyL => "KeyL"
	KeyM => "KeyM"
	KeyN => "KeyN"
	KeyO => "KeyO"
	KeyP => "KeyP"
	KeyQ => "KeyQ"
	KeyR => "KeyR"
	KeyS => "KeyS"
	KeyT => "KeyT"
	KeyU => "KeyU"
	KeyV => "KeyV"
	KeyW => "KeyW"
	KeyX => "KeyX"
	KeyY => "KeyY"
	KeyZ => "KeyZ"
	Digit0 => "Digit0"
	Digit1 => "Digit1"
	Digit2 => "Digit2"
	Digit3 => "Digit3"
	Digit4 => "Digit4"
	Digit5 => "Digit5"
	Digit6 => "Digit6"
	Digit7 => "Digit7"
	Digit8 => "Digit8"
	Digit9 => "Digit9"
	Backquote => "Backquote"
	Minus => "Minus"
	Equal => "Equal"
	BracketLeft => "BracketLeft"
	BracketRight => "BracketRight"
	Backslash => "Backslash"
	Semicolon => "Semicolon"
	Quote => "Quote"
	Comma => "Comma"
	Period => "Period"
	Slash => "Slash"
}

modifier_to_str : Playwright.Modifier -> Str
modifier_to_str = |modifier| match modifier {
	Control => "Control"
	Shift => "Shift"
	Alt => "Alt"
	Meta => "Meta"
	ControlOrMeta => "ControlOrMeta"
}

## Build a combo string like "Control+Shift+KeyA" from modifiers and a key.
key_combo_str : Playwright.Key, List(Playwright.Modifier) -> Str
key_combo_str = |key, modifiers| {
	key_str = key_to_str(key)
	match modifiers {
		[] => key_str
		_ => Str.join_with(modifiers.map(modifier_to_str).append(key_str), "+")
	}
}

# Escape a literal for use inside a /.../ regex in a selector engine: regex
# metacharacters and the delimiting slash get a backslash, and whitespace
# control characters become their escape sequences so the selector stays one
# line. Byte-level is safe here because every escaped character is ASCII and
# UTF-8 continuation bytes never collide with ASCII.
regex_escape : Str -> Str
regex_escape = |s| {
	bytes = Str.to_utf8(s).fold([], |acc, b|
		match b {
			9 => acc.concat([92, 116])
			10 => acc.concat([92, 110])
			13 => acc.concat([92, 114])
			36 | 40 | 41 | 42 | 43 | 46 | 47 | 63 | 91 | 92 | 93 | 94 | 123 | 124 | 125 => acc.concat([92, b])
			_ => acc.append(b)
		})
	match Str.from_utf8(bytes) {
		Ok(escaped) => escaped
		# Unreachable: the input was a Str and only ASCII was inserted.
		Err(_) => s
	}
}

timeout_to_ms : Playwright.Timeout -> U64
timeout_to_ms = |t| match t {
	TimeoutMilliseconds(ms) => ms
	NoTimeout => 0
}

# The effective deadline for one assert, in the driver's terms: 0 means poll
# forever.
assert_timeout_ms = |page, t| match t {
	PageTimeout => timeout_to_ms(page.context.browser.timeout)
	TimeoutMilliseconds(ms) => ms
	NoTimeout => 0
}

# One request to the driver. Since Playwright 1.64 a call's deadline travels
# in `metadata.timeout`, not in its params, and a call without one waits
# forever. Every request goes through [encode_request], which takes the deadline as
# an argument, so no call can leave it out by accident.
Request(params, metadata) : {
	id : U64,
	guid : Str,
	method : Str,
	params : params,
	metadata : metadata,
}

# `Within(ms)` gives the call a deadline, 0 meaning none, like the driver's.
# `NoDeadline` is for the calls that never wait, which carry no timeout in
# Playwright's own client either.
Deadline : [Within(U64), NoDeadline]

# The request, encoded for [send_message!] or an exec_*_command!.
encode_request : U64, Str, Str, _, Deadline -> List(U8)
encode_request = |id, guid, method, params, deadline|
	match deadline {
		Within(timeout) => {
			req : Request(_, { timeout : U64 })
			req = { id, guid, method, params, metadata: { timeout } }
			Str.to_utf8(Json.to_str(req))
		}

		NoDeadline => {
			req : Request(_, {})
			req = { id, guid, method, params, metadata: {} }
			Str.to_utf8(Json.to_str(req))
		}
	}

# [encode_request] for a request carrying an F64, which NaN and the
# infinities keep from encoding. None of these calls waits, so none has a
# deadline.
encode_request_try : U64, Str, Str, _ -> Try(List(U8), _)
encode_request_try = |id, guid, method, params| {
	req : Request(_, {})
	req = { id, guid, method, params, metadata: {} }
	Json.to_str_try(req).map_ok(Str.to_utf8)
}

# The deadline of an action on `page`: its browser's [Timeout].
## Send one of the page's history commands, `goBack`, `goForward` or
## `reload`, and wait for the load event of the page it lands on, within
## the browser's timeout.
history_step! : Playwright.Page([NavigateError(Str), ..e]), Str => Try({}, [NavigateError(Str), ..e])
history_step! = |page, method| {
	params : { waitUntil : Str }
	params = { waitUntil: wait_until_to_str(Load) }
	exec_command!(page, encode_request(msg_id, page.page_guid, method, params, page_deadline(page)), |m| NavigateError(m))
}

page_deadline : Playwright.Page(_) -> Deadline
page_deadline = |page| Within(timeout_to_ms(page.context.browser.timeout))

wait_until_to_str : Playwright.WaitUntil -> Str
wait_until_to_str = |wait_until| match wait_until {
	Load => "load"
	DomContentLoaded => "domcontentloaded"
	NetworkIdle => "networkidle"
	Commit => "commit"
}

browser_type_to_name : Playwright.BrowserType -> Str
browser_type_to_name = |browser_type| match browser_type {
	Chromium(_) => "chromium"
	Firefox => "firefox"
	WebKit => "webkit"
}

channel_to_name : Playwright.Channel -> Str
channel_to_name = |channel| match channel {
	DefaultChannel => ""
	Full => "chromium"
	Chrome => "chrome"
	MsEdge => "msedge"
	Custom(name) => name
}

# Shared command plumbing
#
# Almost every command is "serialize a message, send it, wait for the matching
# response, map a driver error into the command's own tag". These helpers below
# hold that shape once, so the per-command functions only build their message
# and name their error tag.

# The strict-aware bodies of the selector commands. The page-level methods
# pass `Bool.False`, keeping Playwright's own page.click-style behavior where
# a multi-match selector acts on the first match. [Element] methods pass
# `Bool.True`, so a selector that matches more than one element is an error
# instead of a silent action on the first.

click_impl! = |page, selector, strict| {
	params : SelectorParams
	params = { selector, strict }
	msg = encode_request(msg_id, page.frame_guid, "click", params, page_deadline(page))
	exec_command!(page, msg, |m| ClickError(m))
}

fill_impl! = |page, selector, value, strict| {
	params : FillParams
	params = { selector, value, strict }
	msg = encode_request(msg_id, page.frame_guid, "fill", params, page_deadline(page))
	exec_command!(page, msg, |m| FillError(m))
}

hover_impl! = |page, selector, strict| {
	params : SelectorParams
	params = { selector, strict }
	msg = encode_request(msg_id, page.frame_guid, "hover", params, page_deadline(page))
	exec_command!(page, msg, |m| HoverError(m))
}

focus_impl! = |page, selector, strict| {
	params : SelectorParams
	params = { selector, strict }
	msg = encode_request(msg_id, page.frame_guid, "focus", params, page_deadline(page))
	exec_command!(page, msg, |m| FocusError(m))
}

blur_impl! = |page, selector, strict| {
	params : SelectorParams
	params = { selector, strict }
	msg = encode_request(msg_id, page.frame_guid, "blur", params, page_deadline(page))
	exec_command!(page, msg, |m| BlurError(m))
}

# An empty list of options deselects everything: the driver takes it like
# the missing `options` that Playwright's own client sends for that.
select_option_impl! = |page, selector, options, strict, force| {
	params : SelectOptionParams
	params = { selector, strict, force, options: options.map(select_option_entry) }
	msg = encode_request(msg_id, page.frame_guid, "selectOption", params, page_deadline(page))
	link = send_to_page!(page, msg)?
	read_until_id!(link, msg_id, |bytes| decode_selected_values(bytes))
}

select_option_entry : Playwright.OptionMatch -> SelectOptionEntry
select_option_entry = |option| match option {
	Value(value) => { valueOrLabel: Err(Missing), value: Ok(value), label: Err(Missing), index: Err(Missing) }
	Label(label) => { valueOrLabel: Err(Missing), value: Err(Missing), label: Ok(label), index: Err(Missing) }
	ValueOrLabel(text) => { valueOrLabel: Ok(text), value: Err(Missing), label: Err(Missing), index: Err(Missing) }
	Index(index) => { valueOrLabel: Err(Missing), value: Err(Missing), label: Err(Missing), index: Ok(index) }
}

decode_selected_values : List(U8) -> Try(List(Str), [SelectOptionError(Str)])
decode_selected_values = |bytes| {
	decoded : Try(SelectOptionResponse, [DecodeError])
	decoded = decode_json(bytes)
	match decoded {
		Ok(response) =>
			match response.error {
				Ok(err) => Err(SelectOptionError(err.error.message))
				Err(_) =>
					match response.result {
						Ok(result) => Ok(result.values)
						Err(_) => Err(SelectOptionError(raw_message(bytes)))
					}
				}
		Err(_) => Err(SelectOptionError(raw_message(bytes)))
	}
}

# The clock commands go to the page's browser context, which owns the clock.
# Their replies are read with the page's routes, so a request held by
# with_routes! still gets its answer while a command waits. None of them
# waits on the page, so none has a timeout, as in Playwright's own client.
clock_command! = |clock, method, params| {
	page = clock.page
	msg = encode_request(msg_id, page.context.context_guid, method, params, NoDeadline)
	exec_command!(page, msg, |m| ClockError(m))
}

clock_time_command! = |clock, method, time|
	match time {
		EpochMillis(ms) => clock_command!(clock, method, { timeNumber: ms })
		# The driver reads an empty string as 1970-01-01.
		DateString(text) if text.is_empty() => Err(ClockError("Invalid date: the string is empty"))
		DateString(text) => clock_command!(clock, method, { timeString: text })
	}

clock_time_shape : Str
clock_time_shape = "Write a date like \"2024-02-02\", or a date and time like \"2024-02-02T08:00\", \"2024-02-02T08:00:00Z\" or \"2024-02-02T08:00:00.000+01:00\"."

# What is wrong with a [ClockTime] literal, if anything. It takes the ISO
# 8601 forms that every JavaScript engine reads alike: a date, then
# optionally `T` and a time of day, then optionally `Z` or an offset. The
# days are counted here, since the driver reads February 30 as March 2.
check_clock_time : Str -> Try({}, Str)
check_clock_time = |text| {
	bytes = Str.to_utf8(text)
	year = digits_at(bytes, 0, 4) ? |_| clock_time_shape
	month = digits_at(bytes, 5, 2) ? |_| clock_time_shape
	day = digits_at(bytes, 8, 2) ? |_| clock_time_shape
	if bytes.get(4) != Ok(45) or bytes.get(7) != Ok(45) {
		Err(clock_time_shape)
	} else if month < 1 or month > 12 {
		Err("There is no month ${month.to_str()}.")
	} else if day < 1 or day > days_in_month(year, month) {
		Err("There is no day ${day.to_str()} in month ${month.to_str()} of the year ${year.to_str()}.")
	} else {
		match bytes.get(10) {
			Err(_) => Ok({})
			Ok(84) => check_time_of_day(bytes.drop_first(11))
			Ok(_) => Err(clock_time_shape)
		}
	}
}

# Hours and minutes, and what may follow them: seconds, then a fraction of
# a second in one to three digits, then the zone.
check_time_of_day : List(U8) -> Try({}, Str)
check_time_of_day = |bytes| {
	hour = digits_at(bytes, 0, 2) ? |_| clock_time_shape
	minute = digits_at(bytes, 3, 2) ? |_| clock_time_shape
	if bytes.get(2) != Ok(58) {
		Err(clock_time_shape)
	} else if hour > 23 {
		Err("There is no hour ${hour.to_str()}. A day ends at 23:59.")
	} else if minute > 59 {
		Err("There is no minute ${minute.to_str()}.")
	} else if bytes.get(5) != Ok(58) {
		check_zone(bytes.drop_first(5))
	} else {
		second = digits_at(bytes, 6, 2) ? |_| clock_time_shape
		if second > 59 {
			Err("There is no second ${second.to_str()}.")
		} else if bytes.get(8) != Ok(46) {
			check_zone(bytes.drop_first(8))
		} else {
			fraction = count_leading_digits(bytes.drop_first(9))
			if fraction >= 1 and fraction <= 3 {
				check_zone(bytes.drop_first(9 + fraction))
			} else {
				Err(clock_time_shape)
			}
		}
	}
}

# Nothing, `Z`, or an offset like `+01:00`, and then the end.
check_zone : List(U8) -> Try({}, Str)
check_zone = |bytes|
	match bytes.first() {
		Err(_) => Ok({})
		Ok(90) => if bytes.len() == 1 { Ok({}) } else { Err(clock_time_shape) }
		Ok(sign) if sign == 43 or sign == 45 => {
			hour = digits_at(bytes, 1, 2) ? |_| clock_time_shape
			minute = digits_at(bytes, 4, 2) ? |_| clock_time_shape
			if bytes.get(3) != Ok(58) or bytes.len() != 6 {
				Err(clock_time_shape)
			} else if hour > 23 or minute > 59 {
				Err("There is no offset of ${hour.to_str()} hours and ${minute.to_str()} minutes.")
			} else {
				Ok({})
			}
		}

		Ok(_) => Err(clock_time_shape)
	}

days_in_month : U64, U64 -> U64
days_in_month = |year, month|
	if month == 2 {
		if (year % 4 == 0 and year % 100 != 0) or year % 400 == 0 { 29 } else { 28 }
	} else if month == 4 or month == 6 or month == 9 or month == 11 {
		30
	} else {
		31
	}

# The number that `count` digits spell, starting at index `from`.
digits_at : List(U8), U64, U64 -> Try(U64, [NotDigits])
digits_at = |bytes, from, count| read_digits(bytes.drop_first(from), count, 0)

read_digits : List(U8), U64, U64 -> Try(U64, [NotDigits])
read_digits = |bytes, count, so_far|
	if count == 0 {
		Ok(so_far)
	} else {
		match bytes.first() {
			Ok(byte) if byte >= 48 and byte <= 57 => read_digits(bytes.drop_first(1), count - 1, so_far * 10 + (byte - 48).to_u64())
			_ => Err(NotDigits)
		}
	}

count_leading_digits : List(U8) -> U64
count_leading_digits = |bytes|
	match bytes.first() {
		Ok(byte) if byte >= 48 and byte <= 57 => 1 + count_leading_digits(bytes.drop_first(1))
		_ => 0
	}

expect check_clock_time("2024-02-02") == Ok({})
expect check_clock_time("2024-02-02T08:00") == Ok({})
expect check_clock_time("2024-02-02T08:00Z") == Ok({})
expect check_clock_time("2024-02-02T08:00:00") == Ok({})
expect check_clock_time("2024-02-02T08:00:00Z") == Ok({})
expect check_clock_time("2024-02-02T08:00:00.5") == Ok({})
expect check_clock_time("2024-02-02T08:00:00.123Z") == Ok({})
expect check_clock_time("2024-02-02T08:00+01:00") == Ok({})
expect check_clock_time("2024-02-02T08:00:00.000-05:30") == Ok({})
expect check_clock_time("2024-02-29") == Ok({})
expect check_clock_time("2000-02-29") == Ok({})
expect check_clock_time("9999-12-31T23:59:59.999+23:59") == Ok({})
expect check_clock_time("") == Err(clock_time_shape)
expect check_clock_time("the day after tomorrow") == Err(clock_time_shape)
expect check_clock_time("Feb 2, 2024") == Err(clock_time_shape)
expect check_clock_time("2024-2-2") == Err(clock_time_shape)
expect check_clock_time("2024/02/02") == Err(clock_time_shape)
expect check_clock_time("2024-02-02 08:00") == Err(clock_time_shape)
expect check_clock_time("2024-02-02T") == Err(clock_time_shape)
expect check_clock_time("2024-02-02T08") == Err(clock_time_shape)
expect check_clock_time("2024-02-02T08:00:") == Err(clock_time_shape)
expect check_clock_time("2024-02-02T08:00:00.") == Err(clock_time_shape)
expect check_clock_time("2024-02-02T08:00:00.1234") == Err(clock_time_shape)
expect check_clock_time("2024-02-02T08:00:00Zulu") == Err(clock_time_shape)
expect check_clock_time("2024-02-02T08:00+0100") == Err(clock_time_shape)
expect check_clock_time("2024-02-02T08:00+01:00 ") == Err(clock_time_shape)
expect check_clock_time("2024-02-02Z") == Err(clock_time_shape)
expect check_clock_time("2024-13-01") == Err("There is no month 13.")
expect check_clock_time("2024-00-01") == Err("There is no month 0.")
expect check_clock_time("2024-01-00") == Err("There is no day 0 in month 1 of the year 2024.")
expect check_clock_time("2023-02-29") == Err("There is no day 29 in month 2 of the year 2023.")
expect check_clock_time("1900-02-29") == Err("There is no day 29 in month 2 of the year 1900.")
expect check_clock_time("2024-04-31") == Err("There is no day 31 in month 4 of the year 2024.")
expect check_clock_time("2024-02-02T24:00") == Err("There is no hour 24. A day ends at 23:59.")
expect check_clock_time("2024-02-02T08:60") == Err("There is no minute 60.")
expect check_clock_time("2024-02-02T08:00:60") == Err("There is no second 60.")
expect check_clock_time("2024-02-02T08:00+24:00") == Err("There is no offset of 24 hours and 0 minutes.")
expect match Playwright.ClockTime.from_quote("2024-02-02T08:00:00Z") {
	Ok(DateString(text)) => text == "2024-02-02T08:00:00Z"
	_ => Bool.False
}
expect match Playwright.ClockTime.from_quote("2023-02-29") {
	Err(BadQuotedBytes(problem)) => problem == "There is no day 29 in month 2 of the year 2023."
	_ => Bool.False
}

storage_kind_str : [Local, Session] -> Str
storage_kind_str = |kind| match kind {
	Local => "local"
	Session => "session"
}

decode_storage_items : List(U8) -> Try(List(Playwright.StorageItem), [WebStorageError(Str)])
decode_storage_items = |bytes| {
	decoded : Try(StorageItemsResponse, [DecodeError])
	decoded = decode_json(bytes)
	match decoded {
		Ok(response) =>
			match response.error {
				Ok(err) => Err(WebStorageError(err.error.message))
				Err(_) =>
					match response.result {
						Ok(result) => Ok(result.items)
						Err(_) => Err(WebStorageError(raw_message(bytes)))
					}
				}
		Err(_) => Err(WebStorageError(raw_message(bytes)))
	}
}

text_content_impl! = |page, selector, strict| {
	params : SelectorParams
	params = { selector, strict }
	msg = encode_request(msg_id, page.frame_guid, "textContent", params, page_deadline(page))
	match exec_nullable_string_command!(page, msg, |m| TextContentError(m))? {
		Ok(value) => Ok(value)
		Err(ValueIsNull) => Err(TextContentNotFound)
	}
}

input_value_impl! = |page, selector, strict| {
	params : SelectorParams
	params = { selector, strict }
	msg = encode_request(msg_id, page.frame_guid, "inputValue", params, page_deadline(page))
	exec_string_command!(page, msg, |m| InputValueError(m), InputValueNotFound)
}

get_attribute_impl! = |page, selector, attribute_name, strict| {
	params : GetAttributeParams
	params = { selector, name: attribute_name, strict }
	msg = encode_request(msg_id, page.frame_guid, "getAttribute", params, page_deadline(page))
	match exec_nullable_string_command!(page, msg, |m| AttributeError(m))? {
		Ok(value) => Ok(value)
		Err(ValueIsNull) => Err(AttributeNotFound)
	}
}

is_visible_impl! = |page, selector, strict| {
	params : StrictSelectorParams
	params = { selector, strict }
	msg = encode_request(msg_id, page.frame_guid, "isVisible", params, NoDeadline)
	read_child! = send_to_page!(page, msg)?

	response = read_until_bool_response!(read_child!, msg_id)?

	match response.error {
		Ok(err) => Err(IsVisibleError(err.error.message))
		Err(_) =>
			match response.result {
				Ok(result) => Ok(result.value)
				Err(_) => Err(IsVisibleNoResult)
			}
		}
}

wait_for_impl! = |page, selector, state, strict| {
	state_str = match state {
		Visible => "visible"
		Hidden => "hidden"
		Attached => "attached"
		Detached => "detached"
	}

	params : WaitForSelectorParams
	params = { selector, state: state_str, strict }
	msg = encode_request(msg_id, page.frame_guid, "waitForSelector", params, page_deadline(page))
	exec_command!(page, msg, |m| WaitForTimeout(m))
}

set_checked_impl! = |page, selector, desired, strict| {
	desired_str = if desired "true" else "false"
	strict_str = if strict "true" else "false"
	# `Json.to_str` emits a quoted, fully escaped literal, so a selector
	# containing quotes or backslashes (`input[type="checkbox"]`, which is
	# the form most people write) survives the trip into JS source.
	selector_js = Json.to_str(selector)
	js =
		\\(() => {
		\\    const els = document.querySelectorAll(${selector_js});
		\\    if (els.length === 0) return 'ElementNotFound';
		\\    if (${strict_str} && els.length > 1) return 'strict mode violation: ' + els.length + ' elements match ' + ${selector_js};
		\\    const el = els[0];
		\\    if (el.checked === ${desired_str}) return 'ok';
		\\    el.checked = ${desired_str};
		\\    el.dispatchEvent(new Event('input', {bubbles: true}));
		\\    el.dispatchEvent(new Event('change', {bubbles: true}));
		\\    return 'ok';
		\\})()
	result = Playwright.evaluate!(page, js)?
	if result == "ok" {
		Ok({})
	} else {
		Err(CheckError(result))
	}
}

bounding_box_impl! = |page, selector, strict| {
	# Wait for element to be visible first (matches Playwright's auto-wait behavior)
	wait_for_impl!(page, selector, Visible, strict)?

	# Query for the element to get its element handle guid
	query_params : StrictSelectorParams
	query_params = { selector, strict }
	query_msg = encode_request(msg_id, page.frame_guid, "querySelector", query_params, NoDeadline)
	read_child! = send_to_page!(page, query_msg)?

	element_response = read_until_element_handle_response!(read_child!, msg_id)?

	match element_response.error {
		Ok(err) => Err(BoundingBoxError(err.error.message))
		Err(_) =>
			match element_response.result {
				Ok(result) =>
					match result.element {
						Ok(element_ref) => {
							# The guid is copied out of the decoded response before it goes
							# into another message: re-encoding the decoded Str itself
							# releases its buffer before Json.to_str reads it, and the
							# boundingBox call segfaults under the LLVM backends.
							element_guid = "${element_ref.guid}"
							box_msg = encode_request(msg_id, element_guid, "boundingBox", {}, NoDeadline)
							box_read! = send_to_page!(page, box_msg)?

							box_response = read_until_bounding_box_response!(box_read!, msg_id)?

							match box_response.error {
								Ok(box_err) => Err(BoundingBoxError(box_err.error.message))
								Err(_) =>
									match box_response.result {
										Ok(box_result) =>
											match box_result.value {
												Ok(box) => Ok({ x: box.x, y: box.y, width: box.width, height: box.height })
												Err(_) => Err(ElementNotVisible)
											}
										Err(_) => Err(ElementNotVisible)
									}
								}
						}
						Err(_) => Err(ElementNotFound)
					}
				Err(_) => Err(ElementNotFound)
			}
		}
}

# The expect-based assertion bodies. Each is one `expect` call on the frame,
# the same protocol method every official Playwright client's assertions go
# through: the driver re-checks the page until the expectation holds or the
# timeout expires, and enforces strictness for single-element expressions.
#
# The response carries no result beyond success. A failure is an error
# response with the details in `errorDetails` beside it: the last received
# value, whether the timeout expired, and a message of its own for usage
# errors like strict mode violations. exec_expect! turns a timed-out check
# into AssertionFailed with a message the caller builds from the received
# value, and everything else into ExpectError with the driver's message.

expect_text_impl! = |page, t, selector, expression, want, match_substring, is_not, to_msg| {
	timeout_ms = assert_timeout_ms(page, t)
	params : ExpectTextParams
	params = { selector, expression, expectedText: [{ string: want, matchSubstring: match_substring, normalizeWhiteSpace: Bool.True }], isNot: is_not }
	msg = encode_request(msg_id, page.frame_guid, "expect", params, Within(timeout_ms))
	exec_expect!(page, timeout_ms, msg, to_msg)
}

expect_value_impl! = |page, t, selector, want, is_not, to_msg| {
	timeout_ms = assert_timeout_ms(page, t)
	params : ExpectTextParams
	params = { selector, expression: "to.have.value", expectedText: [{ string: want, matchSubstring: Bool.False, normalizeWhiteSpace: Bool.False }], isNot: is_not }
	msg = encode_request(msg_id, page.frame_guid, "expect", params, Within(timeout_ms))
	exec_expect!(page, timeout_ms, msg, to_msg)
}

expect_texts_impl! = |page, t, selector, wants, to_msg| {
	timeout_ms = assert_timeout_ms(page, t)
	expected = List.map(wants, |w| { string: w, matchSubstring: Bool.False, normalizeWhiteSpace: Bool.True })
	params : ExpectTextParams
	params = { selector, expression: "to.have.text.array", expectedText: expected, isNot: Bool.False }
	msg = encode_request(msg_id, page.frame_guid, "expect", params, Within(timeout_ms))
	exec_expect!(page, timeout_ms, msg, to_msg)
}

expect_attribute_impl! = |page, t, selector, attribute_name, want, is_not, to_msg| {
	timeout_ms = assert_timeout_ms(page, t)
	params : ExpectAttributeParams
	params = { selector, expression: "to.have.attribute.value", expressionArg: attribute_name, expectedText: [{ string: want, matchSubstring: Bool.False, normalizeWhiteSpace: Bool.False }], isNot: is_not }
	msg = encode_request(msg_id, page.frame_guid, "expect", params, Within(timeout_ms))
	exec_expect!(page, timeout_ms, msg, to_msg)
}

expect_state_impl! = |page, t, selector, expression, is_not, to_msg| {
	timeout_ms = assert_timeout_ms(page, t)
	params : ExpectStateParams
	params = { selector, expression, isNot: is_not }
	msg = encode_request(msg_id, page.frame_guid, "expect", params, Within(timeout_ms))
	exec_expect!(page, timeout_ms, msg, to_msg)
}

expect_checked_impl! = |page, t, selector, desired, to_msg| {
	timeout_ms = assert_timeout_ms(page, t)
	# to.be.checked reads its target state from expectedValue, which travels
	# as a protocol-serialized {checked: Bool} object.
	params : ExpectCheckedParams
	params = { selector, expression: "to.be.checked", expectedValue: { value: { o: [{ k: "checked", v: { b: desired } }] }, handles: [] }, isNot: Bool.False }
	msg = encode_request(msg_id, page.frame_guid, "expect", params, Within(timeout_ms))
	exec_expect!(page, timeout_ms, msg, to_msg)
}

expect_count_impl! = |page, t, selector, want, is_not, to_msg| {
	timeout_ms = assert_timeout_ms(page, t)
	params : ExpectCountParams
	params = { selector, expression: "to.have.count", expectedNumber: want, isNot: is_not }
	msg = encode_request(msg_id, page.frame_guid, "expect", params, Within(timeout_ms))
	exec_expect!(page, timeout_ms, msg, to_msg)
}

expect_regex_impl! = |page, t, selector, expression, regex_source, is_not, to_msg| {
	timeout_ms = assert_timeout_ms(page, t)
	params : ExpectRegexParams
	params = { selector, expression, expectedText: [{ regexSource: regex_source, regexFlags: "" }], isNot: is_not }
	msg = encode_request(msg_id, page.frame_guid, "expect", params, Within(timeout_ms))
	exec_expect!(page, timeout_ms, msg, to_msg)
}

expect_page_regex_impl! = |page, t, expression, regex_source, is_not, to_msg| {
	timeout_ms = assert_timeout_ms(page, t)
	params : ExpectPageRegexParams
	params = { expression, expectedText: [{ regexSource: regex_source, regexFlags: "" }], isNot: is_not }
	msg = encode_request(msg_id, page.frame_guid, "expect", params, Within(timeout_ms))
	exec_expect!(page, timeout_ms, msg, to_msg)
}

expect_page_text_impl! = |page, t, expression, want, match_substring, normalize, is_not, to_msg| {
	timeout_ms = assert_timeout_ms(page, t)
	# Title and URL are claims about the page, so the message carries no
	# selector: the driver reads document.title / location.href directly.
	params : ExpectPageTextParams
	params = { expression, expectedText: [{ string: want, matchSubstring: match_substring, normalizeWhiteSpace: normalize }], isNot: is_not }
	msg = encode_request(msg_id, page.frame_guid, "expect", params, Within(timeout_ms))
	exec_expect!(page, timeout_ms, msg, to_msg)
}

exec_expect! = |page, timeout_ms, message_bytes, to_msg| {
	browser = page.context.browser
	write_child! = browser.write_stdin!
	read_child! = page_link(page)
	send_message!(write_child!, message_bytes)?
	bytes = read_until_id!(read_child!, msg_id, |b| Ok(b))?

	match decode_expect_response(bytes) {
		Err(_) => Err(UnexpectedExpectResponse(raw_message(bytes)))
		Ok(response) =>
			match response.error {
				Err(_) => Ok({})
				Ok(err) => {
					details =
						match response.errorDetails {
							Ok(d) => d
							Err(_) => { timedOut: Err(Missing), customErrorMessage: Err(Missing) }
						}
					timed_out = details.timedOut.ok_or(Bool.False)
					if timed_out {
						Err(AssertionFailed("${to_msg(expect_received(bytes))} (timed out after ${timeout_ms.to_str()}ms)"))
					} else {
						match details.customErrorMessage {
							Ok(m) => Err(ExpectError(m))
							Err(_) => Err(ExpectError(err.error.message))
						}
					}
				}
			}
	}
}

## The last value the driver saw before giving up, extracted for the failure
## message. Each serialized shape gets its own fully-required decode of the
## raw response, tried in turn like decode_nullable_string_value: one deep
## record full of optional fields sends the JSON decoder's specialization
## into a blowup, and routing by what decodes is the established pattern here
## anyway. `Received` carries strings and state words raw and lists
## pre-rendered, so each assertion picks the quoting that reads best.
## `NullReceived` is a null the driver actually read (a missing attribute),
## `NoElement` is nothing matching the selector.
expect_received = |bytes|
	match decode_expect_received_str(bytes) {
		Ok(m) => Received(m.errorDetails.received.value.s)
		Err(_) =>
			match decode_expect_received_int(bytes) {
				Ok(m) => Received(m.errorDetails.received.value.n.to_str())
				Err(_) =>
					match decode_expect_received_bool(bytes) {
						Ok(m) => Received(if m.errorDetails.received.value.b "true" else "false")
						Err(_) =>
							match decode_expect_received_texts(bytes) {
								Ok(m) => {
									rendered = List.map(m.errorDetails.received.value.a, |item| "\"${item.s}\"")
									Received("[${Str.join_with(rendered, ", ")}]")
								}
								Err(_) =>
									match decode_expect_received_null(bytes) {
										Ok(m) => if m.errorDetails.received.value.v == "null" NullReceived else NoElement
										Err(_) => NoElement
									}
							}
					}
			}
	}

## Send a command message and wait for its response. The shared tail of every
## command that returns nothing: a driver error goes through `to_err`.
exec_command! = |page, message_bytes, to_err| {
	browser = page.context.browser
	write_child! = browser.write_stdin!
	read_child! = page_link(page)
	send_message!(write_child!, message_bytes)?
	response = read_until_response!(read_child!, msg_id)?

	match response.error {
		Ok(err) => Err(to_err(err.error.message))
		Err(_) => Ok({})
	}
}

## Send a command message whose response carries a plain string value.
## A driver error goes through `to_err`, an absent value becomes `missing`.
exec_string_command! = |page, message_bytes, to_err, missing| {
	browser = page.context.browser
	write_child! = browser.write_stdin!
	read_child! = page_link(page)
	send_message!(write_child!, message_bytes)?
	response = read_until_plain_string_response!(read_child!, msg_id)?

	match response.error {
		Ok(err) => Err(to_err(err.error.message))
		Err(_) =>
			match response.result {
				Ok(result) =>
					match result.value {
						Ok(value) => Ok(value)
						Err(_) => Err(missing)
					}
				Err(_) => Err(missing)
			}
		}
}

## Send a command message whose response carries a nullable string value.
## A driver error goes through `to_err`. Returns `Ok(Ok(value))` or
## `Ok(Err(ValueIsNull))` for the caller to map.
exec_nullable_string_command! = |page, message_bytes, to_err| {
	browser = page.context.browser
	write_child! = browser.write_stdin!
	read_child! = page_link(page)
	send_message!(write_child!, message_bytes)?
	read_until_nullable_string_response!(read_child!, msg_id, to_err)
}

## Send a message through the page's browser and hand back the reader, for
## commands that consume the response with their own decoder.
send_to_page! = |page, message_bytes| {
	browser = page.context.browser
	write_child! = browser.write_stdin!
	send_message!(write_child!, message_bytes)?
	Ok(page_link(page))
}

# Message ID used for all commands.
#
# The Playwright protocol uses message IDs to match responses to requests,
# designed for async/parallel usage where multiple commands are in flight.
#
# We use a constant ID because our usage is fully synchronous:
# - We send one command and wait for its response before sending the next
# - We use `read_until_response!` which blocks until the matching response arrives
# - Message order is guaranteed
# - Event messages (which we skip) don't have matching IDs
#
# This simplifies the API by not requiring callers to thread Browser state.
# If async/parallel commands are needed in the future, this would need to change
# to use unique incrementing IDs per command.
msg_id : U64
msg_id = 1000

## Deadline for one read from or write to the driver's pipe. The platform
## wants one and reads zero as "expired already", so this stands in for the
## blocking pipe the framing is written against: far longer than any driver
## call, and still an end to a pipe that has gone silent without closing. A
## driver that dies closes its stdout, which the framing sees as EOF.
pipe_timeout_ms : U64
pipe_timeout_ms = 86_400_000

## What a read that runs dry means: the driver's stdout is only closed once
## the process behind it is gone. Reported rather than crashed, so a program
## that used a browser after closing it gets an error it can handle.
driver_gone : Str
driver_gone = "roc-playwright: the driver closed its stdout, the Playwright process has probably died"

## `/bin/sh -c` script: runs the driver (`$0`, args `$@`) as a child of the
## shell, on the shell's stdin. Stdin goes through fd 3 because dash gives a
## background job /dev/null before `<&0` applies.
driver_behind_sh : Str
driver_behind_sh = "exec 3<&0; \"$0\" \"$@\" <&3 3<&- & exec 3<&-; wait $!"


encode_u32_le : U32 -> List(U8)
encode_u32_le = |n| [
	n.bitwise_and(0xFF).to_u8_wrap(),
	n.shr_zf_wrap(8).bitwise_and(0xFF).to_u8_wrap(),
	n.shr_zf_wrap(16).bitwise_and(0xFF).to_u8_wrap(),
	n.shr_zf_wrap(24).bitwise_and(0xFF).to_u8_wrap(),
]

decode_u32_le : List(U8) -> U32
decode_u32_le = |bytes| {
	b0 = bytes.get(0).ok_or(0).to_u32()
	b1 = bytes.get(1).ok_or(0).to_u32()
	b2 = bytes.get(2).ok_or(0).to_u32()
	b3 = bytes.get(3).ok_or(0).to_u32()
	b0.bitwise_or(b1.shl_wrap(8)).bitwise_or(b2.shl_wrap(16)).bitwise_or(b3.shl_wrap(24))
}

## Send a length-prefixed message to the driver.
send_message! = |write_child!, message_bytes| {
	# The length prefix is 32 bits, so a message over 4 GiB cannot be framed.
	# Wrapping would corrupt the stream, so crash loudly instead. This is probably
	# only reachable through enormous file-upload payloads?
	if message_bytes.len() > 4294967295 {
		crash "roc-playwright: message exceeds the 4 GiB limit of the wire format"
	} else {
		length_bytes = encode_u32_le(message_bytes.len().to_u32_wrap())
		write_child!(length_bytes)?
		write_child!(message_bytes)
	}
}

## Receive one length-prefixed message from the driver. A read hands back
## whatever has arrived, which can end inside a message or run past it, so
## this starts from `pending`, the bytes already read past the last message,
## reads chunks until it holds a whole message, and returns that message with
## the bytes after it.
##
## Nothing outlives a call, so the bytes read past a message are handed from
## one read to the next within a command and settled when it ends (see
## settle!). A driver that is gone is `DriverIoFailed`, from read_chunk!.
receive_message! = |read_chunk!, pending| {
	var $bytes = pending
	while $bytes.len() < 4 {
		$bytes = $bytes.concat(read_chunk!({})?)
	}
	length = decode_u32_le($bytes.take_first(4)).to_u64()
	while $bytes.len() < 4 + length {
		$bytes = $bytes.concat(read_chunk!({})?)
	}
	Ok({ message: $bytes.take_first(4 + length).drop_first(4), rest: $bytes.drop_first(4 + length) })
}

## End a command with nothing left over. The bytes read past its reply are
## read on to the end of the message they stop in, and every message among
## them is handled as the read loop would have: a held request is answered
## from `link`'s routes, everything else is skipped. A `Request` or `Route`
## announced without its `route` event yet is read on to that event, which
## the driver emits in the same synchronous step (see Intercepted), so the
## next command never meets a route it was not told about.
settle! = |link, pending, intercepted, announced|
	if pending.is_empty() and !announced {
		Ok({})
	} else {
		{ message, rest } = receive_message!(link.read_chunk!, pending)?
		next = answer_route!(link, message, intercepted)?
		settle!(link, rest, next, still_announced(link.routes, message, announced))
	}

## Whether a held request is announced but not yet routed after `message`. The
## driver announces every navigation's request but holds only those `rules`
## match, so a request no rule matches is never routed and is not waited for.
still_announced : List(RouteRule), List(U8), Bool -> Bool
still_announced = |rules, message, announced|
	match decode_event(message) {
		Err(_) => announced
		Ok(event) =>
			if event.method == Ok("route") {
				Bool.False
			} else if event.method == Ok("__create__") {
				match event.params {
					Ok(params) => announced or params.type == Ok("Route") or (params.type == Ok("Request") and is_held(rules, params))
					Err(_) => announced
				}
			} else {
				announced
			}
	}

## Whether `rules` hold the request a `__create__` announces.
is_held : List(RouteRule), EventParams -> Bool
is_held = |rules, params|
	match params.initializer {
		Ok(init) => {
			request = { url: init.url ?? "", method: init.method ?? "" }
			rules.any(|rule| rule_matches(rule, request))
		}

		Err(_) => Bool.False
	}

# A navigation's request, which the driver announces whether or not a rule holds it.
announced_request : List(U8)
announced_request = Str.to_utf8("{\"guid\":\"page@1\",\"method\":\"__create__\",\"params\":{\"type\":\"Request\",\"guid\":\"request@1\",\"initializer\":{\"url\":\"http://127.0.0.1/\",\"method\":\"GET\"}}}")

expect !still_announced([], announced_request, Bool.False)
expect !still_announced([{ pattern: "https://elsewhere.example/**", method: AnyMethod, action: Abort(Failed) }], announced_request, Bool.False)
expect still_announced([{ pattern: "http://127.0.0.1/**", method: AnyMethod, action: Abort(Failed) }], announced_request, Bool.False)

decode_create_message : List(U8) -> Try(CreateMessage, [DecodeError])
decode_create_message = |bytes| decode_json(bytes)

decode_response_message : List(U8) -> Try(ResponseMessage, [DecodeError])
decode_response_message = |bytes| decode_json(bytes)

decode_bool_response : List(U8) -> Try(BoolResponseMessage, [DecodeError])
decode_bool_response = |bytes| decode_json(bytes)

decode_int_response : List(U8) -> Try(IntResponseMessage, [DecodeError])
decode_int_response = |bytes| decode_json(bytes)

decode_plain_string_response : List(U8) -> Try(PlainStringResponseMessage, [DecodeError])
decode_plain_string_response = |bytes| decode_json(bytes)

decode_null_value_response : List(U8) -> Try(NullValueResponseMessage, [DecodeError])
decode_null_value_response = |bytes| decode_json(bytes)

decode_id_check : List(U8) -> Try(IdCheckMessage, [DecodeError])
decode_id_check = |bytes| decode_json(bytes)

decode_browser_type_create : List(U8) -> Try(BrowserTypeCreateMessage, [DecodeError])
decode_browser_type_create = |bytes| decode_json(bytes)

decode_bounding_box_response : List(U8) -> Try(BoundingBoxResponseMessage, [DecodeError])
decode_bounding_box_response = |bytes| decode_json(bytes)

decode_element_handle_response : List(U8) -> Try(ElementHandleResponseMessage, [DecodeError])
decode_element_handle_response = |bytes| decode_json(bytes)

decode_expect_response : List(U8) -> Try(ExpectResponseMessage, [DecodeError])
decode_expect_response = |bytes| decode_json(bytes)

decode_expect_received_str : List(U8) -> Try(ExpectReceivedStr, [DecodeError])
decode_expect_received_str = |bytes| decode_json(bytes)

decode_expect_received_int : List(U8) -> Try(ExpectReceivedInt, [DecodeError])
decode_expect_received_int = |bytes| decode_json(bytes)

decode_expect_received_bool : List(U8) -> Try(ExpectReceivedBool, [DecodeError])
decode_expect_received_bool = |bytes| decode_json(bytes)

decode_expect_received_null : List(U8) -> Try(ExpectReceivedNull, [DecodeError])
decode_expect_received_null = |bytes| decode_json(bytes)

decode_expect_received_texts : List(U8) -> Try(ExpectReceivedTexts, [DecodeError])
decode_expect_received_texts = |bytes| decode_json(bytes)

decode_json = |bytes|
	match Str.from_utf8(bytes) {
		Ok(s) => Json.parse(s).map_err(|_| DecodeError)
		Err(_) => Err(DecodeError)
	}

initialize_browser! = |write_child!, read_chunk!, close_child!, browser_type, headless, timeout, args| {
	# Send initial message to initialize the connection
	init_params : InitializeParams
	init_params = { sdkLanguage: "javascript" }
	init_msg = encode_request(1, "", "initialize", init_params, NoDeadline)
	send_message!(write_child!, init_msg)?

	# Read initialization responses until we get the id:1 response
	browser_type_name = browser_type_to_name(browser_type)
	{ guid: browser_type_guid, rest: after_init } = read_init_and_find_browser_type!(read_chunk!, browser_type_name)?

	# Now launch the browser.
	# Always give the launch 30s (matching Playwright's default). The
	# user-provided timeout is for action/navigation operations only.
	# The driver's protocol validator rejects `channel: null`, so an unset
	# channel must be a structurally different message, not a null field.
	launch_bytes =
		match browser_type {
			Chromium(DefaultChannel) | Firefox | WebKit => {
				launch_params : LaunchParams
				launch_params = { headless, args }
				launch_msg = encode_request(2, browser_type_guid, "launch", launch_params, Within(30000))
				launch_msg
			}

			Chromium(channel) => {
				launch_channel_params : LaunchChannelParams
				launch_channel_params = { headless, args, channel: channel_to_name(channel) }
				launch_channel_msg = encode_request(2, browser_type_guid, "launch", launch_channel_params, Within(30000))
				launch_channel_msg
			}
		}
	send_message!(write_child!, launch_bytes)?

	# Read browser creation response
	{ guid: browser_guid, rest: after_browser } = read_until_browser_guid!(read_chunk!, after_init)?

	# Read the launch response (id:2)
	_launch_response = read_until_response!({ read_chunk!, write_child!, routes: [], frame_guid: "", pending: after_browser }, 2)?

	# The child-bound closures are punned into the Browser record by name.
	Ok(Playwright.Browser.{
		write_stdin!: write_child!,
		read_chunk!,
		close_child!,
		browser_guid,
		timeout,
	})
}

read_init_and_find_browser_type! = |read_chunk!, browser_type_name|
	read_init_loop!(read_chunk!, browser_type_name, "", [])

read_init_loop! = |read_chunk!, browser_type_name, found_guid, pending| {
	{ message: bytes, rest } = receive_message!(read_chunk!, pending)?

	# Check if this is the final id:1 response
	match decode_id_check(bytes) {
		Ok(id_msg) =>
			match id_msg.id {
				Ok(1) =>
				# We're done - return the browser type GUID we found
					if Str.is_empty(found_guid) {
						Err(BrowserTypeNotFound(browser_type_name))
					} else {
						Ok({ guid: found_guid, rest })
					}

				_ => {
					# Not the id:1 response, check if it's a BrowserType create message
					new_guid = extract_browser_type_guid(bytes, browser_type_name, found_guid)
					read_init_loop!(read_chunk!, browser_type_name, new_guid, rest)
				}
			}

		Err(_) => {
			# Couldn't decode id, check if it's a BrowserType create message
			new_guid = extract_browser_type_guid(bytes, browser_type_name, found_guid)
			read_init_loop!(read_chunk!, browser_type_name, new_guid, rest)
		}
	}
}

extract_browser_type_guid : List(U8), Str, Str -> Str
extract_browser_type_guid = |bytes, browser_type_name, default|
	match decode_browser_type_create(bytes) {
		Ok(msg) => {
			is_create = msg.method == Ok("__create__")
			match msg.params {
				Ok(params) => {
					is_browser_type = params.type == Ok("BrowserType")
					name_matches =
						match params.initializer {
							Ok(init) => init.name == Ok(browser_type_name)
							Err(_) => Bool.False
						}

					if is_create and is_browser_type and name_matches {
						match params.guid {
							Ok(guid) => guid
							Err(_) => default
						}
					} else {
						default
					}
				}

				Err(_) => default
			}
		}

		Err(_) => default
	}

read_until_browser_guid! = |read_chunk!, pending| {
	{ message: bytes, rest } = receive_message!(read_chunk!, pending)?

	# The launch response (id:2) arriving before a Browser __create__ event
	# means the launch failed (e.g. timeout expired). Carry the driver's own
	# error message when it sent one.
	is_launch_response = match decode_id_check(bytes) {
		Ok(id_msg) => id_msg.id == Ok(2)
		Err(_) => Bool.False
	}
	if is_launch_response {
		message = match decode_response_message(bytes) {
			Ok(response) =>
				match response.error {
					Ok(err) => err.error.message
					Err(_) => "the driver reported no error message"
				}
			Err(_) => "the driver reported no error message"
		}
		# A driver older than 1.64 still wants the deadline in the launch's
		# params, and its validator says so before anything else happens.
		if message.contains("timeout: expected float") {
			Err(UnsupportedDriver(message))
		} else {
			Err(BrowserLaunchFailed(message))
		}
	} else {
		match decode_create_message(bytes) {
			Ok(msg) =>
				if msg.params.type == "Browser" {
					Ok({ guid: msg.params.guid, rest })
				} else {
					read_until_browser_guid!(read_chunk!, rest)
				}

			Err(_) => read_until_browser_guid!(read_chunk!, rest)
		}
	}
}

## Skip messages until a `__create__` event for `wanted_type` arrives, then
## return its guid and the bytes read past it, for the read that follows.
read_until_create_guid! = |read_chunk!, wanted_type, pending| {
	{ message: bytes, rest } = receive_message!(read_chunk!, pending)?

	match decode_create_message(bytes) {
		Ok(msg) =>
			if msg.params.type == wanted_type {
				Ok({ guid: msg.params.guid, rest })
			} else {
				read_until_create_guid!(read_chunk!, wanted_type, rest)
			}

		Err(_) => read_until_create_guid!(read_chunk!, wanted_type, rest)
	}
}

read_until_page_and_frame! = |read_chunk!|
	read_page_frame_loop!(read_chunk!, "", "", [])

read_page_frame_loop! = |read_chunk!, found_page, found_frame, pending| {
	# If we have both, we're done
	if Str.is_empty(found_page) or Str.is_empty(found_frame) {
		{ message: bytes, rest } = receive_message!(read_chunk!, pending)?

		match decode_create_message(bytes) {
			Ok(msg) => {
				new_page =
					if msg.params.type == "Page" {
						msg.params.guid
					} else {
						found_page
					}

				new_frame =
					if msg.params.type == "Frame" {
						msg.params.guid
					} else {
						found_frame
					}

				read_page_frame_loop!(read_chunk!, new_page, new_frame, rest)
			}

			# Not a create message, keep reading
			Err(_) => read_page_frame_loop!(read_chunk!, found_page, found_frame, rest)
		}
	} else {
		Ok({ page_guid: found_page, frame_guid: found_frame, rest: pending })
	}
}

## Read messages until one carries the expected id, then hand its bytes to
## `handle`. Everything else on the stream (events, responses to other ids,
## anything without an id field) is skipped.
## `link` is where to read from and, for a page with routes, where to write
## the answers to the `route` events that arrive while waiting (see
## page_link). Every other message is skipped.
##
## A command ends here, so whatever was read past the reply is settled
## before it returns (see settle!), starting from `link.pending`, the bytes
## an earlier read in the same command left.
read_until_id! = |link, expected_id, handle|
	read_until_id_loop!(link, expected_id, handle, no_intercepted, link.pending)

read_until_id_loop! = |link, expected_id, handle, intercepted, pending| {
	{ message: bytes, rest } = receive_message!(link.read_chunk!, pending)?
	has_expected_id = match decode_id_check(bytes) {
		Ok(id_msg) => id_msg.id == Ok(expected_id)
		Err(_) => Bool.False
	}
	if has_expected_id {
		result = handle(bytes)
		settle!(link, rest, intercepted, Bool.False)?
		result
	} else {
		still_intercepted = answer_route!(link, bytes, intercepted)?
		read_until_id_loop!(link, expected_id, handle, still_intercepted, rest)
	}
}

## Stand-in for a matching response whose body did not decode, which happens
## for commands like goto to data: URLs where the result is `{}`.
empty_response : U64 -> ResponseMessage
empty_response = |id| {
	id: Ok(id),
	guid: Err(Missing),
	method: Err(Missing),
	result: Err(Missing),
	error: Err(Missing),
}

## The raw message text, for embedding in decode-failure errors.
raw_message : List(U8) -> Str
raw_message = |bytes| Str.from_utf8(bytes).ok_or("<invalid utf8>")

read_until_response! = |read_child!, expected_id|
	read_until_id!(read_child!, expected_id, |bytes|
		match decode_response_message(bytes) {
			Ok(msg) => Ok(msg)
			Err(_) => Ok(empty_response(expected_id))
		})

## Bool responses always carry a value, so a decode failure is a bug and
## surfaces as UnexpectedBoolResponse with the raw message.
read_until_bool_response! = |read_child!, expected_id|
	read_until_id!(read_child!, expected_id, |bytes|
		decode_bool_response(bytes).map_err(|_| UnexpectedBoolResponse(raw_message(bytes))))

## Int responses always carry a value, so a decode failure is a bug and
## surfaces as UnexpectedIntResponse with the raw message.
read_until_int_response! = |read_child!, expected_id|
	read_until_id!(read_child!, expected_id, |bytes|
		decode_int_response(bytes).map_err(|_| UnexpectedIntResponse(raw_message(bytes))))

read_until_plain_string_response! = |read_child!, expected_id|
	read_until_id!(read_child!, expected_id, |bytes|
		decode_plain_string_response(bytes).map_err(|_| UnexpectedStringResponse(raw_message(bytes))))

read_until_nullable_string_response! = |read_child!, expected_id, to_err|
	read_until_id!(read_child!, expected_id, |bytes| decode_nullable_string_value(bytes, to_err))

## Decode a nullable-string command response by trying each wire shape's
## decoder in turn, most specific first. Routing must go by what actually
## decodes, not by sniffing the raw bytes for substrings like `"s":` - a
## plain-string value whose *content* contains them (JSON in a text node or
## attribute) would be misrouted. The parser fails the whole message on a
## field-shape mismatch, so each shape only decodes under its own decoder.
##
##   {"error": ...}                      driver error   -> Err(to_err(message))
##   {"result": {"value": {"s": ...}}}   serialized     -> Ok(Ok(s))
##   {"result": {"value": "..."}}        plain string   -> Ok(Ok(value))
##   {"result": {"value": {"v": ...}}}   null/undefined -> Ok(Err(ValueIsNull))
##   {"result": {}} or no result         absent value   -> Ok(Err(ValueIsNull))
decode_nullable_string_value = |bytes, to_err|
	match decode_response_message(bytes) {
		Ok(response) =>
			match response.error {
				Ok(err) => Err(to_err(err.error.message))
				Err(_) =>
					match response.result {
						Ok(result) =>
							match result.value {
								Ok(serialized) => Ok(Ok(serialized.s))
								Err(_) => Ok(Err(ValueIsNull))
							}
						Err(_) => Ok(Err(ValueIsNull))
					}
				}

		Err(_) =>
			match decode_plain_string_response(bytes) {
				Ok(response) =>
					match response.error {
						Ok(err) => Err(to_err(err.error.message))
						Err(_) =>
							match response.result {
								Ok(result) =>
									match result.value {
										Ok(value) => Ok(Ok(value))
										Err(_) => Ok(Err(ValueIsNull))
									}
								Err(_) => Ok(Err(ValueIsNull))
							}
						}

				Err(_) =>
					match decode_null_value_response(bytes) {
						Ok(_) => Ok(Err(ValueIsNull))
						Err(_) => Err(DecodeError)
					}
			}
	}

## Wait for the querySelector response. Routing goes by what decodes, never by
## sniffing the raw bytes (see decode_nullable_string_value): every field of
## ElementHandleResponseMessage is optional, so a found element, a no-match
## `{"result": {}}` and a driver error all decode, with the absent parts
## coming back Missing. Only an undecodable response maps to "no element".
read_until_element_handle_response! = |read_child!, expected_id|
	read_until_id!(read_child!, expected_id, |bytes|
		match decode_element_handle_response(bytes) {
			Ok(msg) => Ok(msg)
			Err(_) => Ok(no_element_response(expected_id))
		})

no_element_response : U64 -> ElementHandleResponseMessage
no_element_response = |id| {
	id: Ok(id),
	result: Ok({ element: Err(Missing) }),
	error: Err(Missing),
}

## Wait for the boundingBox response, routed by decoding like
## read_until_element_handle_response!. A response whose value is absent or
## not a box (`{"result": {}}`, or a null value, which fails the decode) maps
## to a Missing value, which the caller reports as ElementNotVisible.
read_until_bounding_box_response! = |read_child!, expected_id|
	read_until_id!(read_child!, expected_id, |bytes|
		match decode_bounding_box_response(bytes) {
			Ok(msg) => Ok(msg)
			Err(_) => Ok(no_bounding_box_response(expected_id))
		})

no_bounding_box_response : U64 -> BoundingBoxResponseMessage
no_bounding_box_response = |id| {
	id: Ok(id),
	result: Ok({ value: Err(Missing) }),
	error: Err(Missing),
}

# --- Request routing ---
#
# Interception is event-driven: once a page has patterns, the driver holds
# every matching request and emits a `route` event, preceded by `__create__`
# events for the Request (which carries the URL) and the Route (which names
# the request). Nothing proceeds until the client answers the Route. With a
# synchronous client that means answering inside the read loop: whenever a
# command on a routed page waits for its response, the loop tracks those
# creates and answers the routes it meets from the page's rules.

# What the read loop needs: where to read, and, for a page with routes,
# where to write the answers, the routes to answer with, and the frame a
# `Hold` records its held request in, plus `pending`, the bytes an earlier
# read in the same command left (see receive_message!). Built by
# browser_link (no routes, so no frame either) and page_link (the page's).
# A read that follows another one in a command sets `pending` to the bytes
# it left.
browser_link = |browser| {
	read_chunk!: browser.read_chunk!,
	write_child!: browser.write_stdin!,
	routes: [],
	frame_guid: "",
	pending: [],
}

page_link = |page| {
	read_chunk!: page.context.browser.read_chunk!,
	write_child!: page.context.browser.write_stdin!,
	routes: page.routes,
	frame_guid: page.frame_guid,
	pending: [],
}

## Install `routes` on the page and tell the driver which URLs to hold for
## an answer. An empty list switches interception off again. The driver
## does its own matching with the same glob rules, so every `route` event
## that arrives is for a URL at least one of these rules matches.
set_routes! = |page, routes| {
	routed = Page.{ context: page.context, page_guid: page.page_guid, frame_guid: page.frame_guid, routes }
	msg = encode_request(msg_id, page.page_guid, "setNetworkInterceptionPatterns", { patterns: routes.map(|rule| { glob: rule.pattern }) }, NoDeadline)
	exec_command!(routed, msg, |m| RouteError(m))?
	Ok(routed)
}

# Route answers go out while another command's response is awaited, so they
# carry their own id: the loop skips their responses, since it only ever
# hands back the id it was asked for.
route_msg_id : U64
route_msg_id = 1001

# The driver's `__create__` events and the page's `route` event, decoded
# with one shape: the fields a given event lacks come back Missing.
EventMessage : {
	method : Try(Str, [Missing]),
	params : Try(EventParams, [Missing]),
}

EventParams : {
	type : Try(Str, [Missing]),
	guid : Try(Str, [Missing]),
	initializer : Try(EventInitializer, [Missing]),
	route : Try(GuidRef, [Missing]),
}

EventInitializer : {
	url : Try(Str, [Missing]),
	method : Try(Str, [Missing]),
	request : Try(GuidRef, [Missing]),
}

GuidRef : { guid : Str }

decode_event : List(U8) -> Try(EventMessage, [DecodeError])
decode_event = |bytes| decode_json(bytes)

# The Request and Route objects announced so far in one read loop, so that a
# `route` event can be traced back to its URL and method. One loop's worth
# of tracking is enough: the driver creates the Request, creates the Route,
# and emits the event in one synchronous step (`_requestInterceptor` in
# playwright-core's pageDispatcher), so no command's reply can land between
# them, and nothing else announces a Request first: `request` events are
# subscription-gated and this client never subscribes.
Intercepted : {
	requests : List({ guid : Str, url : Str, method : Str }),
	routes : List({ guid : Str, request : Str }),
}

no_intercepted : Intercepted
no_intercepted = { requests: [], routes: [] }

# Track a `__create__`, answer a `route`, ignore everything else. Returns the
# tracking state for the next message.
answer_route! = |link, bytes, intercepted|
	match decode_event(bytes) {
		Err(_) => Ok(intercepted)
		Ok(event) =>
			match event.params {
				Err(_) => Ok(intercepted)
				Ok(params) =>
					if event.method == Ok("__create__") {
						Ok(track_created(intercepted, params))
					} else if event.method == Ok("route") {
						match params.route {
							Ok(route) => {
								reply_to_route!(link, route.guid, intercepted)?
								Ok(intercepted)
							}

							Err(_) => Ok(intercepted)
						}
					} else {
						Ok(intercepted)
					}
			}
	}

track_created : Intercepted, EventParams -> Intercepted
track_created = |intercepted, params| {
	guid = params.guid ?? ""
	if params.type == Ok("Request") {
		match params.initializer {
			Ok(init) => { ..intercepted, requests: intercepted.requests.append({ guid, url: init.url ?? "", method: init.method ?? "" }) }
			Err(_) => intercepted
		}
	} else if params.type == Ok("Route") {
		match params.initializer {
			Ok(init) =>
				match init.request {
					Ok(request) => { ..intercepted, routes: intercepted.routes.append({ guid, request: request.guid }) }
					Err(_) => intercepted
				}

			Err(_) => intercepted
		}
	} else {
		intercepted
	}
}

# Answer one held request. The first rule matching its URL and method
# decides. A request no rule matches goes through, which happens only when
# the rule it was held for was removed since (the driver holds nothing
# else). A route that cannot be traced back to its request breaks the
# contract Intercepted rests on, so it crashes rather than answer with a
# guess: a wrong guess would stage the wrong failure, and letting it
# through would reach the server, and neither would be noticed.
reply_to_route! = |link, route_guid, intercepted| {
	unannounced = "roc-playwright: a held request (route ${route_guid}) was never announced to this read loop, so its URL and method are unknown. This is a bug in roc-playwright, please report it with the test that hit it."
	route =
		match intercepted.routes.keep_if(|r| r.guid == route_guid).first() {
			Ok(found) => found
			Err(_) => crash unannounced
		}
	request =
		match intercepted.requests.keep_if(|r| r.guid == route.request).first() {
			Ok(found) => found
			Err(_) => crash unannounced
		}

	bytes =
		match first_match(link.routes, request) {
			Ok({ action: Fulfill(response), .. }) => answer_bytes(route_guid, Fulfill(response))
			Ok({ action: Abort(reason), .. }) => answer_bytes(route_guid, Abort(reason))
			Ok({ action: Continue, .. }) => answer_bytes(route_guid, Continue)
			# A held request is not answered: it is written down on the page
			# (an evaluate whose reply this loop skips like any route answer's),
			# where release! or the end of the with_routes! block finds it.
			Ok({ action: Hold, depth }) => evaluate_bytes(route_msg_id, link.frame_guid, hold_expression(route_guid, depth))
			Err(_) => answer_bytes(route_guid, Continue)
		}

	send_message!(link.write_child!, bytes)
}

# The action of the first rule matching the request, and the rule's depth:
# its place counted from the end of the list. A nested with_routes! block
# puts its rules in front of the ones already there, so a rule's depth stays
# the same however many blocks open inside its own, and a block's own rules
# are the ones deeper than the list it started from is long.
first_match : List(RouteRule), { url : Str, method : Str, .. } -> Try({ action : RouteAction, depth : U64 }, [NoRuleMatches])
first_match = |rules, request|
	match rules {
		[] => Err(NoRuleMatches)
		[rule, .. as rest] =>
			if rule_matches(rule, request) {
				Ok({ action: rule.action, depth: rest.len() + 1 })
			} else {
				first_match(rest, request)
			}
	}

is_hold : RouteAction -> Bool
is_hold = |action|
	match action {
		Hold => Bool.True
		_ => Bool.False
	}

# The message that answers one intercepted request.
answer_bytes : Str, RouteAnswer -> List(U8)
answer_bytes = |route_guid, answer|
	match answer {
		Fulfill({ status, headers, body }) => {
			params : { status : U16, headers : List({ name : Str, value : Str }), body : Str, isBase64 : Bool }
			params = { status, headers, body: Base64.encode(body), isBase64: Bool.True }
			msg = encode_request(route_msg_id, route_guid, "fulfill", params, NoDeadline)
			msg
		}

		Abort(reason) => {
			params : { errorCode : Str }
			params = { errorCode: abort_error_code(reason) }
			msg = encode_request(route_msg_id, route_guid, "abort", params, NoDeadline)
			msg
		}

		Continue => {
			params : { isFallback : Bool }
			params = { isFallback: Bool.False }
			msg = encode_request(route_msg_id, route_guid, "continue", params, NoDeadline)
			msg
		}
	}

# An `evaluateExpression` on a frame, with the given message id.
evaluate_bytes : U64, Str, Str -> List(U8)
evaluate_bytes = |id, frame_guid, expression| {
	params : EvaluateParams
	params = { expression, isFunction: Bool.False, arg: { value: { v: "undefined" }, handles: [] } }
	encode_request(id, frame_guid, "evaluateExpression", params, NoDeadline)
}

# Held requests live on the page rather than in this process: a route event
# is read inside whichever command's loop it lands in, and that command
# returns nothing but its own result, so the guid has nowhere to go in Roc
# and would be lost by the time release! runs. The page's window outlives
# every command, so the guid is appended to a list there, with the depth of
# the rule that held it (see first_match), and taken back off it by
# take_held_js. A navigation empties the list, which is right: the requests
# it named die with the document. The same goes for a write that fails
# because the document is already on its way out.
hold_expression : Str, U64 -> Str
hold_expression = |route_guid, depth|
	"(window.__roc_playwright_held = (window.__roc_playwright_held || []).concat([{ guid: \"${route_guid}\", depth: ${depth.to_str()} }])).length"

# A JS function that takes the requests held by rules deeper than `above`
# off the page's list and returns their guids. Those held by shallower rules
# stay, since they belong to a with_routes! block that is still open. 0
# takes everything.
take_held_js : U64 -> Str
take_held_js = |above|
	"(() => { const all = window.__roc_playwright_held || []; window.__roc_playwright_held = all.filter((h) => h.depth <= ${above.to_str()}); return all.filter((h) => h.depth > ${above.to_str()}).map((h) => h.guid); })"

take_held_expression : U64 -> Str
take_held_expression = |above|
	"JSON.stringify(${take_held_js(above)}())"

# Takes everything, but resolves only once at least one request is held, or
# the deadline (in milliseconds) has passed. While this promise is pending
# the loop that awaits it keeps writing down the `route` events that arrive,
# so a request the page fires later is seen without a second command. The
# wait runs on the browser's own timers, which a fake [Clock] keeps in
# `__pwClock.builtins`: the page's `Date` and `setTimeout` stand still
# while the clock is paused.
await_held_expression : U64 -> Str
await_held_expression = |deadline_ms|
	Str.join_with(
		[
			"new Promise((resolve) => {",
			"    const real = (globalThis.__pwClock && globalThis.__pwClock.builtins) || globalThis;",
			"    const started = real.Date.now();",
			"    const take = ${take_held_js(0)};",
			"    const check = () => {",
			"        if ((window.__roc_playwright_held || []).length > 0 || real.Date.now() - started > ${deadline_ms.to_str()}) {",
			"            resolve(JSON.stringify(take()));",
			"        } else {",
			"            real.setTimeout(check, 10);",
			"        }",
			"    };",
			"    check();",
			"})",
		],
		"\n",
	)

# A `route` event that arrived while no command was in flight (a request
# the page fired on a timer, or a retry) is still unread in the pipe, and
# would only be written down while the read of the list waits, after the
# driver has already evaluated that read. So the pipe is drained first with
# a command that does nothing: its loop writes down whatever is queued, and
# the driver runs those writes before the read that follows.
drain_routes! = |page| {
	drained = send_to_page!(page, evaluate_bytes(msg_id, page.frame_guid, "0"))?
	_ = read_until_response!(drained, msg_id)?
	Ok({})
}

# The guids of the requests held on the page, waiting up to the browser's
# timeout for the first one (see release!).
await_held! = |page| {
	deadline_ms =
		match page.context.browser.timeout {
			TimeoutMilliseconds(ms) => ms
			NoTimeout => pipe_timeout_ms
		}
	drain_routes!(page)?
	read_held!(page, await_held_expression(deadline_ms))
}

read_held! = |page, expression| {
	link = send_to_page!(page, evaluate_bytes(msg_id, page.frame_guid, expression))?
	read_until_id!(link, msg_id, |bytes|
		match decode_response_message(bytes) {
			Ok(response) =>
				match response.error {
					Ok(err) => Err(RouteError(err.error.message))
					Err(_) =>
						match response.result {
							Ok(result) =>
								match result.value {
									Ok(serialized) => parse_held(serialized.s)
									Err(_) => Ok([])
								}

							Err(_) => Ok([])
						}
				}

			Err(_) => Err(RouteError("roc-playwright: the record of held requests could not be read from the page: ${raw_message(bytes)}"))
		})
}

parse_held : Str -> Try(List(Str), [RouteError(Str), ..e])
parse_held = |json| {
	guids : Try(List(Str), _)
	guids = Json.parse(json)
	guids.map_err(|_| RouteError("roc-playwright: the record of held requests on the page is not a list of route guids: ${json}"))
}

# Answer every held request in turn.
answer_all! = |write_child!, guids, answer|
	match guids {
		[] => Ok({})
		[guid, .. as rest] => {
			send_message!(write_child!, answer_bytes(guid, answer))?
			answer_all!(write_child!, rest, answer)
		}
	}

# What the end of a with_routes! block does with the requests its own rules
# still hold: lets them through, and unlike release! is content with none.
# `page` is the page the block started from, with its rules back in force,
# so the block's own rules are the ones deeper than `page.routes` is long,
# and a request that matched them but is read only now is let through by
# the loop that reads it.
let_through_held! = |page| {
	drain_routes!(page)?
	held = read_held!(page, take_held_expression(page.routes.len()))?
	answer_all!(page.context.browser.write_stdin!, held, Continue)
}

# Whether a rule applies to a request: its pattern matches the URL and its
# method is the request's, or any.
rule_matches : RouteRule, { url : Str, method : Str, .. } -> Bool
rule_matches = |rule, request|
	glob_matches(rule.pattern, request.url) and method_matches(rule.method, request.method)

# The driver reports the method the way the page sent it, and `fetch`
# uppercases the standard ones, so a plain comparison is enough.
method_matches : RouteMethod, Str -> Bool
method_matches = |method, sent|
	match method {
		AnyMethod => Bool.True
		GET => sent == "GET"
		HEAD => sent == "HEAD"
		POST => sent == "POST"
		PUT => sent == "PUT"
		PATCH => sent == "PATCH"
		DELETE => sent == "DELETE"
		OPTIONS => sent == "OPTIONS"
	}

# The driver's name for each reason, from the `errorCode` list of
# Playwright's `route.abort`.
abort_error_code : AbortReason -> Str
abort_error_code = |reason|
	match reason {
		Failed => "failed"
		Aborted => "aborted"
		AccessDenied => "accessdenied"
		AddressUnreachable => "addressunreachable"
		BlockedByClient => "blockedbyclient"
		BlockedByResponse => "blockedbyresponse"
		ConnectionAborted => "connectionaborted"
		ConnectionClosed => "connectionclosed"
		ConnectionFailed => "connectionfailed"
		ConnectionRefused => "connectionrefused"
		ConnectionReset => "connectionreset"
		InternetDisconnected => "internetdisconnected"
		NameNotResolved => "namenotresolved"
		TimedOut => "timedout"
	}

## Whether a URL matches a route pattern, with the rules of Playwright's
## own `globToRegexPattern` (1.61). `*` is `[^/]*`. Two or more stars
## followed by `/` are `(.*/)`, or `((.+/)|)` when a `/` precedes them too,
## and swallow that `/`. Two or more stars anywhere else are `.*`. `{a,b}`
## alternates. `\` escapes the next character. Everything else, `?` and
## `[]` included, stands for itself. The driver matches the same way when
## deciding which requests to hold, so the two never disagree.
glob_matches : Str, Str -> Bool
glob_matches = |pattern, url| match_glob(parse_glob(Str.to_utf8(pattern)), Str.to_utf8(url))

# What one piece of a pattern matches.
GlobPiece : [
	Lit(U8),
	## `[^/]*`
	Star,
	## `.*`
	Any,
	## `(.*/)`: whole segments ending in `/`, at least the `/`
	Segments,
	## `((.+/)|)`: nothing, or whole segments ending in `/`
	SegmentsOpt,
]

# A parsed pattern: pieces, and `{a,b}` groups of alternatives. Playwright
# rejects nested groups, so an alternative is a flat list of pieces.
GlobToken : [Piece(GlobPiece), Group(List(List(GlobPiece)))]

GlobParse : {
	tokens : List(GlobToken),
	## While inside `{ }`: the alternatives finished so far and the current one.
	group : Try({ done : List(List(GlobPiece)), current : List(GlobPiece) }, [Outside]),
	## The last raw byte consumed, for the `/**/` rule.
	prev : Try(U8, [Start]),
}

parse_glob : List(U8) -> List(GlobToken)
parse_glob = |bytes| parse_glob_loop(bytes, { tokens: [], group: Err(Outside), prev: Err(Start) })

parse_glob_loop : List(U8), GlobParse -> List(GlobToken)
parse_glob_loop = |bytes, state|
	match bytes.first() {
		Err(_) =>
			# An unclosed `{` is an error in the driver, which refuses the
			# pattern before we ever match with it. Keep what was parsed.
			match state.group {
				Ok({ done, current }) => state.tokens.append(Group(done.append(current)))
				Err(_) => state.tokens
			}

		# `\`: the next byte literally
		Ok(92) =>
			match bytes.get(1) {
				Ok(next) => parse_glob_loop(bytes.drop_first(2), push_piece(state, Lit(next), next))
				Err(_) => parse_glob_loop(bytes.drop_first(1), push_piece(state, Lit(92), 92))
			}

		# `*`
		Ok(42) => {
			stars = count_leading(bytes, 42)
			rest = bytes.drop_first(stars)
			if stars > 1 {
				if rest.first() == Ok(47) {
					piece = if state.prev == Ok(47) { SegmentsOpt } else { Segments }
					parse_glob_loop(rest.drop_first(1), push_piece(state, piece, 47))
				} else {
					parse_glob_loop(rest, push_piece(state, Any, 42))
				}
			} else {
				parse_glob_loop(rest, push_piece(state, Star, 42))
			}
		}

		# `{`: open a group (a nested one is refused by the driver)
		Ok(123) =>
			match state.group {
				Ok(_) => parse_glob_loop(bytes.drop_first(1), push_piece(state, Lit(123), 123))
				Err(_) => parse_glob_loop(bytes.drop_first(1), { ..state, group: Ok({ done: [], current: [] }), prev: Ok(123) })
			}

		# `}`: close the group
		Ok(125) =>
			match state.group {
				Ok({ done, current }) =>
					parse_glob_loop(bytes.drop_first(1), { tokens: state.tokens.append(Group(done.append(current))), group: Err(Outside), prev: Ok(125) })

				Err(_) => parse_glob_loop(bytes.drop_first(1), push_piece(state, Lit(125), 125))
			}

		# `,`: the next alternative, inside a group
		Ok(44) =>
			match state.group {
				Ok({ done, current }) =>
					parse_glob_loop(bytes.drop_first(1), { ..state, group: Ok({ done: done.append(current), current: [] }), prev: Ok(44) })

				Err(_) => parse_glob_loop(bytes.drop_first(1), push_piece(state, Lit(44), 44))
			}

		Ok(byte) => parse_glob_loop(bytes.drop_first(1), push_piece(state, Lit(byte), byte))
	}

# Add a piece to the current alternative or, outside a group, to the tokens.
push_piece : GlobParse, GlobPiece, U8 -> GlobParse
push_piece = |state, piece, raw|
	match state.group {
		Ok({ done, current }) => { ..state, group: Ok({ done, current: current.append(piece) }), prev: Ok(raw) }
		Err(_) => { ..state, tokens: state.tokens.append(Piece(piece)), prev: Ok(raw) }
	}

count_leading : List(U8), U8 -> U64
count_leading = |bytes, byte|
	match bytes.first() {
		Ok(b) if b == byte => 1 + count_leading(bytes.drop_first(1), byte)
		_ => 0
	}

# Backtracking match of the tokens against the whole subject.
match_glob : List(GlobToken), List(U8) -> Bool
match_glob = |tokens, subject|
	match tokens.first() {
		Err(_) => subject.is_empty()
		Ok(token) => {
			rest = tokens.drop_first(1)
			match token {
				Piece(Lit(byte)) =>
					match subject.first() {
						Ok(next) => next == byte and match_glob(rest, subject.drop_first(1))
						Err(_) => Bool.False
					}

				Piece(Star) => swallow(rest, subject, Bool.False)
				Piece(Any) => swallow(rest, subject, Bool.True)
				Piece(Segments) => after_slash(rest, subject, 0)
				Piece(SegmentsOpt) => match_glob(rest, subject) or after_slash(rest, subject, 1)
				Group(alternatives) => alternatives.any(|alt| match_glob(alt.map(|piece| Piece(piece)).concat(rest), subject))
			}
		}
	}

# A star takes zero characters, then one more at a time, until the rest
# matches or it runs out of characters it may take (a `/` stops it unless
# `across_slashes`).
swallow : List(GlobToken), List(U8), Bool -> Bool
swallow = |rest, subject, across_slashes|
	if match_glob(rest, subject) {
		Bool.True
	} else {
		match subject.first() {
			Err(_) => Bool.False
			Ok(47) => across_slashes and swallow(rest, subject.drop_first(1), across_slashes)
			Ok(_) => swallow(rest, subject.drop_first(1), across_slashes)
		}
	}

# Try the rest after every `/` at index `from` or later.
after_slash : List(GlobToken), List(U8), U64 -> Bool
after_slash = |rest, subject, from|
	match subject.get(from) {
		Err(_) => Bool.False
		Ok(47) => match_glob(rest, subject.drop_first(from + 1)) or after_slash(rest, subject, from + 1)
		Ok(_) => after_slash(rest, subject, from + 1)
	}

expect glob_matches("**/todos", "http://127.0.0.1:8917/todos")
expect !glob_matches("**/todos", "http://127.0.0.1:8917/todos/1")
expect glob_matches("**/todos/*", "http://127.0.0.1:8917/todos/1")
expect !glob_matches("**/todos/*", "http://127.0.0.1:8917/todos/1/edit")
expect glob_matches("**/todos/**", "http://127.0.0.1:8917/todos/1/edit")
expect glob_matches("**/todos/**", "http://127.0.0.1:8917/todos/")
expect glob_matches("http://example.com/*.png", "http://example.com/logo.png")
expect !glob_matches("http://example.com/*.png", "http://example.com/img/logo.png")
expect glob_matches("**/*.{png,jpg,jpeg}", "https://example.com/a/b.jpg")
expect !glob_matches("**/*.{png,jpg,jpeg}", "https://example.com/a/b.gif")
expect glob_matches("**/api/{greeting,other}", "http://x/api/other")
expect !glob_matches("**/api/{greeting,other}", "http://x/api/else")
expect glob_matches("http://x/**/z", "http://x/z")
expect glob_matches("http://x/**/z", "http://x/a/b/z")
expect !glob_matches("http://x/**/z", "http://x/az")
expect glob_matches("http://x/**", "http://x/a/b")
expect glob_matches("http://x/**", "http://x/")
expect glob_matches("**/search?q=*", "http://x/search?q=roc")
expect !glob_matches("**/search?q=*", "http://x/searchXq=roc")
expect glob_matches("**/a\\*b", "http://x/a*b")
expect !glob_matches("**/a\\*b", "http://x/aXb")
expect glob_matches("**", "")
expect !glob_matches("**/todos", "")
