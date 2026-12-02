<!doctype html>
<html>
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<style>html,body{margin:0;padding:0;background:transparent;font-family:Arial,sans-serif;overflow:hidden}#msg{font-size:13px;color:#0f3b27}</style>
</head>
<body>
<div id="box"></div>
<p id="msg"></p>
<script>
  // Runs in its own frame, outside the site's sandbox, so Google's script works. It tells the form two things:
  // the answer token, and how tall the frame must be (the picture challenge is taller than the checkbox).
  var key = new URLSearchParams(location.search).get('k');
  function post(m) { m.source = 'gatherly-captcha'; parent.postMessage(m, '*'); }
  window.gthLoaded = function () {
    window.grecaptcha.render('box', {
      sitekey: key,
      callback: function (t) { post({ token: t }); },
      'expired-callback': function () { post({ token: '' }); },
      'error-callback': function () { document.getElementById('msg').textContent = 'The spam check hit a problem. Please reload the page.'; }
    });
    var last = 0;
    setInterval(function () {
      var f = document.querySelector('iframe[src*="bframe"]');
      var open = false;
      for (var d = f && f.parentElement; d && d !== document.body; d = d.parentElement) {
        var cs = getComputedStyle(d);
        if (cs.visibility === 'visible' && parseInt(cs.height, 10) > 100) { open = true; break; }
      }
      var h = open ? 640 : 84;
      if (h !== last) { last = h; post({ height: h }); }
    }, 300);
  };
  window.addEventListener('message', function (e) {
    if (e.data && e.data.reset && window.grecaptcha) window.grecaptcha.reset();
  });
</script>
<script src="https://www.google.com/recaptcha/api.js?onload=gthLoaded&render=explicit" async defer></script>
</body>
</html>
