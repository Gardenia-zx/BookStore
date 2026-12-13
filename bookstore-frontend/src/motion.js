import jq from 'jquery';
import 'bootstrap/dist/js/bootstrap.bundle';
import Swiper from 'swiper/bundle';
import 'swiper/css/bundle';
import Viewloader from 'viewloader';

const reduced = matchMedia('(prefers-reduced-motion: reduce)');
const drawers = new WeakMap();
const shelves = new Map();
let hero, homeActive = true, paused = reduced.matches;
const duration = () => reduced.matches ? 0 : 400;
const a11y = {
  prevSlideMessage: '上一组图书', nextSlideMessage: '下一组图书',
  firstSlideMessage: '已经是第一组', lastSlideMessage: '已经是最后一组',
  paginationBulletMessage: '前往第 {{index}} 张', slideLabelMessage: '第 {{index}} 张，共 {{slidesLength}} 张',
  containerRoleDescriptionMessage: '轮播', itemRoleDescriptionMessage: '幻灯片'
};

function updatePlayback() {
  if (!hero) return;
  const stop = paused || reduced.matches || !homeActive || document.hidden;
  if (stop) hero.autoplay.stop(); else hero.autoplay.start();
  const button = document.getElementById('carousel-pause');
  const userPaused = paused || reduced.matches;
  button.textContent = userPaused ? '播放' : '暂停';
  button.setAttribute('aria-label', userPaused ? '播放横幅轮播' : '暂停横幅轮播');
  button.setAttribute('aria-pressed', String(userPaused));
}

function heroCarousel(node) {
  hero = new Swiper(node, {
    loop: true, speed: reduced.matches ? 0 : 1000, grabCursor: true,
    autoplay: {delay: 5000, disableOnInteraction: false, pauseOnMouseEnter: true},
    keyboard: {enabled: true, onlyInViewport: true}, a11y,
    on: {
      slideChange(swiper) {
        node.querySelectorAll('[data-slide-button]').forEach(button => {
          if (Number(button.dataset.slideButton) === swiper.realIndex) button.setAttribute('aria-current', 'true');
          else button.removeAttribute('aria-current');
        });
      }
    }
  });
  node.querySelectorAll('[data-slide-button]').forEach(button => button.addEventListener('click', () => {
    hero.slideToLoop(Number(button.dataset.slideButton));
  }));
  document.getElementById('carousel-pause').addEventListener('click', () => {
    paused = !paused;
    updatePlayback();
  });
  // Moving content stops while keyboard users interact with the banner.
  node.addEventListener('focusin', () => hero.autoplay.stop());
  node.addEventListener('focusout', event => {if (!node.contains(event.relatedTarget)) updatePlayback();});
  updatePlayback();
  return {destroy: () => hero.destroy()};
}

export function setHomeActive(active) {
  homeActive = active;
  updatePlayback();
  if (active) requestAnimationFrame(() => {
    hero?.update();
    shelves.forEach(swiper => swiper.update());
  });
}

function finishDrawer(dialog) {
  drawers.get(dialog)?.cancel();
  drawers.delete(dialog);
  dialog.close();
  delete dialog.dataset.motion;
  if (!document.querySelector('dialog[open]')) document.documentElement.classList.remove('drawer-visible');
}

export function closeDrawer(dialog, immediate = false) {
  if (!dialog.open) return;
  if (immediate || reduced.matches) {finishDrawer(dialog); return;}
  if (dialog.dataset.motion === 'closing') return;
  const from = getComputedStyle(dialog).transform;
  drawers.get(dialog)?.cancel();
  dialog.dataset.motion = 'closing';
  const animation = dialog.animate([{transform: from}, {transform: 'translateX(100%)'}], {
    duration: duration(), easing: 'cubic-bezier(.4,0,1,1)', fill: 'both'
  });
  drawers.set(dialog, animation);
  animation.finished.then(() => {if (drawers.get(dialog) === animation) finishDrawer(dialog);}).catch(() => {});
}

export function closeAllDrawers() {
  document.querySelectorAll('dialog[open]').forEach(dialog => closeDrawer(dialog, true));
}

export function openDrawer(dialog) {
  if (dialog.open && dialog.dataset.motion !== 'closing') return;
  closeAllDrawers();
  dialog.dataset.motion = 'opening';
  document.documentElement.classList.add('drawer-visible');
  dialog.showModal();
  const animation = dialog.animate([{transform: 'translateX(100%)'}, {transform: 'translateX(0)'}], {
    duration: duration(), easing: 'cubic-bezier(.16,1,.3,1)', fill: 'both'
  });
  drawers.set(dialog, animation);
  animation.finished.then(() => {
    if (drawers.get(dialog) !== animation) return;
    dialog.dataset.motion = 'open';
    drawers.delete(dialog);
    animation.cancel();
  }).catch(() => {});
}

let searchOpen = false;
function toggleSearch(open) {
  const panel = document.getElementById('quick-search-panel');
  const button = document.getElementById('search-open');
  searchOpen = open;
  button.setAttribute('aria-expanded', String(open));
  jq(panel).stop(true, true);
  if (open) {
    panel.hidden = false;
    jq(panel).hide().slideDown(duration(), () => document.getElementById('quick-query').focus());
  } else {
    jq(panel).slideUp(duration(), () => {panel.hidden = true; panel.style.display = '';});
  }
}
export function closeSearch() {if (searchOpen) toggleSearch(false);}

export function destroyShelf(container) {
  const swiper = shelves.get(container);
  if (swiper) {
    jq(container).find('[data-toggle="tooltip"]').tooltip('dispose');
    swiper.destroy(true, true);
    shelves.delete(container);
  }
  container.querySelectorAll('.reveal-pending').forEach(node => observer.unobserve(node));
}

export function mountShelf(container) {
  container.classList.add('swiper', 'book-shelf');
  container.setAttribute('aria-label', container.closest('section').querySelector('h2').textContent);
  const grid = container.querySelector('.book-grid');
  grid.classList.add('swiper-wrapper');
  grid.querySelectorAll('.book-card').forEach(card => card.classList.add('swiper-slide'));
  const controls = document.createElement('div');
  controls.className = 'shelf-controls';
  const previous = document.createElement('button'), next = document.createElement('button');
  for (const [button, label, icon] of [[previous, '上一组图书', '←'], [next, '下一组图书', '→']]) {
    button.type = 'button'; button.textContent = icon; button.title = label;
    button.setAttribute('aria-label', label); button.setAttribute('data-toggle', 'tooltip');
    controls.append(button);
  }
  const progress = document.createElement('div'); progress.className = 'shelf-progress';
  container.append(controls, progress);
  const swiper = new Swiper(container, {
    speed: reduced.matches ? 0 : 500, slidesPerView: 2, slidesPerGroup: 2, spaceBetween: 18,
    grabCursor: true, watchOverflow: true, a11y, observer: true, observeParents: true,
    breakpoints: {743: {slidesPerView: 4, slidesPerGroup: 2, spaceBetween: 24}, 1200: {slidesPerView: 6, slidesPerGroup: 3, spaceBetween: 28}},
    navigation: {prevEl: previous, nextEl: next},
    pagination: {el: progress, type: 'progressbar'}
  });
  shelves.set(container, swiper);
  jq(controls).find('button').tooltip({trigger: 'hover', placement: 'top', animation: !reduced.matches});
}

const observer = new IntersectionObserver(entries => entries.forEach(entry => {
  if (!entry.isIntersecting) return;
  entry.target.classList.remove('reveal-pending');
  entry.target.classList.add('revealed');
  observer.unobserve(entry.target);
}), {threshold: 0.04});

export function reveal(scope = document) {
  scope.querySelectorAll('.book-card, .browse-tile, .category-grid a, .reading-callout-inner').forEach((node, index) => {
    if (node.classList.contains('revealed') || reduced.matches) return;
    node.style.setProperty('--reveal-delay', (index % 6) * 45 + 'ms');
    node.classList.add('reveal-pending'); observer.observe(node);
  });
}

export function enterView(section) {
  if (!section || reduced.matches) return;
  section.animate([{opacity: .25, transform: 'translateY(12px)'}, {opacity: 1, transform: 'translateY(0)'}], {duration: 320, easing: 'ease-out'});
}

export function animateCart(trigger) {
  if (reduced.matches) return;
  const count = document.getElementById('cart-count');
  count.animate([{transform: 'scale(1)'}, {transform: 'scale(1.65)'}, {transform: 'scale(1)'}], {duration: 450});
  trigger?.animate([{transform: 'scale(1)'}, {transform: 'scale(.94)'}, {transform: 'scale(1)'}], {duration: 250});
}

export function initMotion() {
  Viewloader({heroCarousel}).callViews();
  document.querySelectorAll('dialog').forEach(dialog => {
    dialog.addEventListener('cancel', event => {event.preventDefault(); closeDrawer(dialog);});
    dialog.addEventListener('close', () => {
      if (!document.querySelector('dialog[open]')) document.documentElement.classList.remove('drawer-visible');
    });
  });
  document.getElementById('search-open').addEventListener('click', () => toggleSearch(!searchOpen));
  document.addEventListener('click', event => {
    if (!event.target.closest('#quick-search-panel, #search-open')) closeSearch();
    if (!event.target.closest('.mega')) document.querySelectorAll('.mega[open]').forEach(menu => {menu.open = false;});
  });
  document.addEventListener('keydown', event => {
    if (event.key !== 'Escape') return;
    if (searchOpen) {closeSearch(); document.getElementById('search-open').focus();}
    document.querySelectorAll('.mega[open]').forEach(menu => {menu.open = false; menu.querySelector('summary').focus();});
  });
  document.querySelectorAll('.mega').forEach(menu => {
    let timer;
    menu.addEventListener('pointerenter', event => {
      if (event.pointerType === 'touch' || !matchMedia('(hover: hover)').matches) return;
      clearTimeout(timer); menu.open = true;
    });
    menu.addEventListener('pointerleave', () => {
      timer = setTimeout(() => {if (!menu.contains(document.activeElement)) menu.open = false;}, 180);
    });
    menu.addEventListener('focusout', event => {if (!menu.contains(event.relatedTarget)) menu.open = false;});
  });
  const top = document.querySelector('.site-top');
  let compact = false;
  const onScroll = () => {
    if (!compact && scrollY > 130) {compact = true; top.classList.add('is-scrolled');}
    else if (compact && scrollY < 40) {compact = false; top.classList.remove('is-scrolled');}
  };
  addEventListener('scroll', onScroll, {passive: true}); onScroll();
  document.addEventListener('visibilitychange', updatePlayback);
  reduced.addEventListener('change', () => {
    paused = reduced.matches;
    hero.params.speed = reduced.matches ? 0 : 1000;
    shelves.forEach(swiper => {swiper.params.speed = reduced.matches ? 0 : 500;});
    document.querySelectorAll('dialog[open]').forEach(dialog => {
      if (dialog.dataset.motion === 'closing') finishDrawer(dialog);
      else {drawers.get(dialog)?.cancel(); drawers.delete(dialog); dialog.dataset.motion = 'open';}
    });
    if (reduced.matches) document.querySelectorAll('.reveal-pending').forEach(node => {observer.unobserve(node); node.classList.remove('reveal-pending');});
    updatePlayback();
  });
  reveal();
}
