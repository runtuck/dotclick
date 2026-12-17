import Foundation

/// Builds the AppleScript used by the optional "Chrome page clicks" feature.
///
/// Safety rule: the only things ever put into the script text are a bundle id from the fixed
/// allowlist below and numbers formatted here. Nothing the user types and nothing read from a
/// web page or another app reaches the script, so it cannot be used to inject AppleScript or
/// JavaScript.
public enum ChromeScript {
    /// Browsers that understand `execute ... javascript`.
    public static let browsers: Set<String> = [
        "com.google.Chrome", "com.google.Chrome.beta", "com.google.Chrome.dev", "com.google.Chrome.canary",
        "com.microsoft.edgemac", "com.brave.Browser",
    ]

    /// AppleScript that returns {window id, active tab id} for the browser's front-most window
    /// containing the point (screen points, CoreGraphics coordinates). Gives up after 3 seconds.
    public static func windowLookup(bundle: String, x: Double, y: Double) -> String? {
        guard browsers.contains(bundle), x.isFinite, y.isFinite,
              abs(x) < 1_000_000, abs(y) < 1_000_000 else { return nil }
        let px = Int(x.rounded()), py = Int(y.rounded())
        return """
        with timeout of 3 seconds
            tell application id "\(bundle)"
                repeat with w in windows
                    set b to bounds of w
                    if \(px) ≥ item 1 of b and \(px) ≤ item 3 of b and \(py) ≥ item 2 of b and \(py) ≤ item 4 of b then return {id of w, id of active tab of w}
                end repeat
            end tell
        end timeout
        """
    }

    /// AppleScript that makes one browser tab click the element at (x, y), given in screen
    /// points relative to the page's top-left. `button` 0 = left, 2 = right; `times` 1 or 2.
    /// The tab is fixed when the run starts, so switching tabs never sends clicks to another
    /// page; if the tab is closed the script fails and the run stops. Gives up after 2 seconds.
    public static func pageClick(bundle: String, windowID: Int, tabID: Int, x: Double, y: Double,
                                 backingScale: Double, button: Int, times: Int) -> String? {
        guard browsers.contains(bundle), windowID > 0, tabID > 0,
              [x, y, backingScale].allSatisfy({ $0.isFinite && abs($0) < 1_000_000 }), backingScale > 0,
              button == 0 || button == 2, times == 1 || times == 2 else { return nil }
        let args = [number(x), number(y), number(backingScale), String(button), String(times)].joined(separator: ",")
        return "with timeout of 2 seconds\ntell application id \"\(bundle)\" to execute tab id \(tabID) of window id \(windowID) javascript \""
            + pageClickJS + "(" + args + ")\"\nend timeout"
    }

    /// Locale-independent number text: always "." as the decimal mark, never grouping.
    static func number(_ v: Double) -> String {
        String(format: "%.3f", locale: Locale(identifier: "en_US_POSIX"), v)
    }

    /// Runs inside the page: converts screen points to CSS pixels (it knows the page zoom),
    /// finds the element under the dot (descending into same-origin iframes) and fires a
    /// pointer and mouse event sequence. Uses single quotes only, since it sits inside an
    /// AppleScript string. Note: events made by a script are marked untrusted
    /// (isTrusted = false), and some sites ignore them.
    public static let pageClickJS = """
    (function(x,y,sc,btn,n){var r=(window.devicePixelRatio||1)/sc;x/=r;y/=r;\
    var d=document,w=window,el=d.elementFromPoint(x,y);\
    while(el&&el.tagName==='IFRAME'){try{var b=el.getBoundingClientRect(),cd=el.contentDocument;if(!cd)break;\
    x-=b.left;y-=b.top;w=el.contentWindow;d=cd;el=d.elementFromPoint(x,y);}catch(e){break;}}\
    if(!el)return 'none';\
    var base={bubbles:true,cancelable:true,composed:true,view:w,clientX:x,clientY:y,button:btn,pointerId:1,pointerType:'mouse',isPrimary:true};\
    function fire(t,ptr,extra){var o=Object.assign({},base,extra);el.dispatchEvent(ptr?new w.PointerEvent(t,o):new w.MouseEvent(t,o));}\
    var down=btn?2:1;\
    for(var i=1;i<=n;i++){fire('pointerdown',1,{buttons:down});fire('mousedown',0,{buttons:down,detail:i});\
    if(i===1&&el.focus)el.focus();fire('pointerup',1,{buttons:0});fire('mouseup',0,{buttons:0,detail:i});\
    if(btn)fire('contextmenu',0,{buttons:0});else fire('click',0,{detail:i});}\
    if(n===2)fire('dblclick',0,{detail:2});return el.tagName;})
    """
}
