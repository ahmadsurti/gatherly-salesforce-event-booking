<!doctype html>
<html>
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<style>html,body{margin:0;padding:0;height:100%;background:transparent;font-family:Arial,sans-serif}</style>
</head>
<body>
<script src="https://checkout.razorpay.com/v1/checkout.js"></script>
<script>
  // Runs in its own full-screen frame (the site's sandbox would block Razorpay's script). The site sends the order after this page says
  // it is ready, so no name, email or phone is ever put in a URL. Razorpay's window then fills the frame.
  // No order is created (Salesforce cannot call Razorpay's API): our booking reference travels as a note, and Razorpay's signed
  // webhook is what confirms the booking. The "paid" message below only tells the site to start waiting for it.
  function post(m) { m.source = 'gatherly-razorpay'; parent.postMessage(m, window.location.origin); }
  var opened = false;
  window.addEventListener('message', function (e) {
    if (e.origin !== window.location.origin || !e.data || !e.data.init || opened) return;
    opened = true;
    var o = e.data.init;
    var rzp = new Razorpay({
      key: o.keyId,
      notes: { booking: o.ref },
      amount: Math.round(o.amount * 100),
      currency: 'INR',
      name: 'Gatherly',
      description: o.description,
      prefill: { name: o.guestName, email: o.guestEmail, contact: o.guestPhone },
      theme: { color: '#0f3b27' },
      handler: function (r) {
        post({ paid: true, paymentId: r.razorpay_payment_id });
      },
      modal: { ondismiss: function () { post({ dismissed: true }); } }
    });
    rzp.on('payment.failed', function (r) {
      post({ failed: true, reason: r && r.error ? r.error.description : '' });
    });
    rzp.open();
  });
  if (typeof Razorpay === 'undefined') post({ error: 'The payment window could not load.' }); else post({ ready: true });
</script>
</body>
</html>
