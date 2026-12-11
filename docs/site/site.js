// Copy buttons
document.querySelectorAll('.copy').forEach(function (b) {
  if (!navigator.clipboard) return;
  b.hidden = false;
  b.setAttribute('aria-label', 'Copy the install command');
  b.addEventListener('click', function () {
    navigator.clipboard.writeText(b.dataset.copy).then(function () {
      b.textContent = 'Copied';
      document.getElementById('said').textContent = 'Copied';
      setTimeout(function () { b.textContent = 'Copy'; document.getElementById('said').textContent = ''; }, 1800);
    }, function () {});
  });
});

// Fade sections in. Only things still below the screen are hidden, and only once the observer exists to show them.
(function () {
  if (!('IntersectionObserver' in window) || matchMedia('(prefers-reduced-motion: reduce)').matches) return;
  var io = new IntersectionObserver(function (list) {
    list.forEach(function (e) {
      if (e.isIntersecting) { e.target.classList.remove('wait'); io.unobserve(e.target); }
    });
  }, { rootMargin: '0px 0px -8% 0px' });
  document.querySelectorAll('.row .wrap > *, .care .wrap, .install .wrap').forEach(function (el) {
    if (el.getBoundingClientRect().top < innerHeight) return;
    el.classList.add('fade', 'wait');
    io.observe(el);
  });
})();
