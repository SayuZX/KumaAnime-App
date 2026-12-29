function connectGallery(rail) {
  const previous = document.getElementById('looksPrev');
  const next = document.getElementById('looksNext');
  const reduce = matchMedia('(prefers-reduced-motion: reduce)');
  let pitch, limit;
  let destination = null;
  let drag = null;

  function sync() {
    const left = rail.scrollLeft;
    previous.disabled = left <= 1;
    next.disabled = left >= limit - 1;
    if (destination !== null && Math.abs(left - destination) <= 1) destination = null;
  }

  function measure() {
    const [first, second] = rail.children;
    pitch = second.getBoundingClientRect().left - first.getBoundingClientRect().left;
    limit = Math.max(0, rail.scrollWidth - rail.clientWidth);
    destination = null;
    sync();
  }

  function go(left) {
    destination = Math.min(limit, Math.max(0, left));
    rail.scrollTo({ left: destination, behavior: reduce.matches ? 'instant' : 'smooth' });
    sync();
  }

  function step(direction) {
    // The final stop can be a fraction of a pitch past the last aligned card.
    const position = destination ?? rail.scrollLeft;
    const index = direction > 0 ? Math.floor((position + 1) / pitch) : Math.ceil((position - 1) / pitch);
    go((index + direction) * pitch);
  }

  previous.addEventListener('click', () => step(-1));
  next.addEventListener('click', () => step(1));
  rail.addEventListener('keydown', event => {
    if (event.altKey || event.ctrlKey || event.metaKey || drag) return;
    switch (event.key) {
      case 'ArrowLeft': step(-1); break;
      case 'ArrowRight': step(1); break;
      case 'Home': go(0); break;
      case 'End': go(limit); break;
      default: return;
    }
    event.preventDefault();
  });

  rail.addEventListener('scroll', sync, { passive: true });
  rail.addEventListener('wheel', () => { destination = null; }, { passive: true });
  rail.addEventListener('pointerdown', event => {
    destination = null;
    if (event.pointerType !== 'mouse' || event.button !== 0) return;
    rail.setPointerCapture(event.pointerId);
    drag = {
      id: event.pointerId, start: event.clientX, left: rail.scrollLeft,
      x: event.clientX, time: event.timeStamp, velocity: 0, moving: false,
    };
  });
  rail.addEventListener('pointermove', event => {
    if (event.pointerId !== drag?.id) return;
    const distance = drag.start - event.clientX;
    if (!drag.moving) {
      if (Math.abs(distance) <= 4) return;
      drag.moving = true;
      rail.classList.add('dragging');
    }
    const elapsed = event.timeStamp - drag.time;
    if (elapsed > 0) {
      const speed = (drag.x - event.clientX) / elapsed;
      drag.velocity = elapsed > 80 ? speed : .55 * speed + .45 * drag.velocity;
      drag.time = event.timeStamp;
      drag.x = event.clientX;
    }
    rail.scrollLeft = drag.left + distance;
  });

  function release(event) {
    if (event.pointerId !== drag?.id) return;
    const { moving, time, velocity } = drag;
    drag = null;
    if (!moving) return;
    const coast = event.type === 'pointerup' && event.timeStamp - time < 80 && !reduce.matches;
    const projected = rail.scrollLeft + (coast ? Math.max(-3, Math.min(3, velocity)) * 160 : 0);
    const aligned = Math.round(projected / pitch) * pitch;
    const closest = Math.abs(limit - projected) < Math.abs(aligned - projected) ? limit : aligned;
    rail.classList.remove('dragging');
    go(closest);
  }
  rail.addEventListener('pointerup', release);
  rail.addEventListener('pointercancel', release);
  rail.addEventListener('lostpointercapture', release);

  previous.parentElement.hidden = false;
  measure();
  // The gap can change with viewport width even while both cards and wrap stay capped.
  window.addEventListener('resize', measure);
}

const gallery = document.getElementById('looksRail');
if (gallery) connectGallery(gallery);

const karaoke = document.querySelector('#features .karaoke');
if (karaoke && 'IntersectionObserver' in window) {
  let visible = false;
  const syncPlayback = () => karaoke.classList.toggle('paused', document.hidden || !visible);
  const observer = new IntersectionObserver(([entry]) => {
    visible = entry.isIntersecting;
    syncPlayback();
  });
  document.addEventListener('visibilitychange', syncPlayback);
  observer.observe(karaoke);
}
