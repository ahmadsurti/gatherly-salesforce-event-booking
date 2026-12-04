<!doctype html>
<html>
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<style>html,body{margin:0;padding:0;background:transparent;font-family:Arial,sans-serif;overflow:hidden}#msg{margin:0;font-size:13px;color:#0f3b27}</style>
</head>
<body>
<div id="box"></div>
<p id="msg"></p>
<script>
  // Cloudflare Turnstile, in its own frame (its script cannot run inside the site's component sandbox). It checks the visitor
  // quietly as soon as the site opens and tells the page one thing: the answer token. 'interaction-only' means nothing is shown
  // unless Cloudflare is not sure, and then a small box appears (before/after-interactive tell the page to show/hide the frame).
  var key = new URLSearchParams(location.search).get('k');
  function post(m) { m.source = 'gatherly-captcha'; parent.postMessage(m, '*'); }
  var widget;
  window.gthLoaded = function () {
    widget = window.turnstile.render('#box', {
      sitekey: key,
      appearance: 'interaction-only',
      callback: function (t) { post({ token: t }); },
      'expired-callback': function () { post({ token: '' }); },
      'timeout-callback': function () { post({ token: '' }); },
      'before-interactive-callback': function () { post({ open: true }); },
      'after-interactive-callback': function () { post({ open: false }); },
      'error-callback': function () {
        post({ token: '', open: true });
        document.getElementById('msg').textContent = 'The spam check hit a problem. Please reload the page.';
        return true;
      }
    });
  };
  window.addEventListener('message', function (e) {
    if (e.data && e.data.reset && window.turnstile) window.turnstile.reset(widget);
  });
</script>
<script src="https://challenges.cloudflare.com/turnstile/v0/api.js?onload=gthLoaded&render=explicit" async defer></script>
</body>
</html>
