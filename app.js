// Cardputer Library: reads projects.json, then each firmware/<id>/info.json,
// and draws one card per project. Everything is built with DOM calls and
// textContent, so text from info.json can never be read as HTML.

(function () {
  'use strict';

  var UNSUPPORTED_TEXT = 'Flashing needs Chrome or Edge on a desktop computer';

  // el('p', {class: 'x'}, 'text', childNode, ...)
  function el(tag, attrs) {
    var node = document.createElement(tag);
    Object.keys(attrs || {}).forEach(function (name) {
      node.setAttribute(name, attrs[name]);
    });
    for (var i = 2; i < arguments.length; i++) {
      var child = arguments[i];
      if (child === null || child === undefined) continue;
      node.appendChild(typeof child === 'string' ? document.createTextNode(child) : child);
    }
    return node;
  }

  function fetchJson(url) {
    return fetch(url, { cache: 'no-cache' }).then(function (response) {
      if (!response.ok) throw new Error('HTTP ' + response.status);
      return response.json();
    });
  }

  function formatSize(bytes) {
    return Math.round(bytes / 1024).toLocaleString('en') + ' KB';
  }

  function formatBytes(bytes) {
    return bytes.toLocaleString('en') + ' bytes';
  }

  function formatDate(iso) {
    var date = new Date(iso);
    if (isNaN(date)) return iso;
    return date.toLocaleDateString('en-GB', { day: 'numeric', month: 'short', year: 'numeric', timeZone: 'UTC' });
  }

  // Key names are written like Markdown code: `Enter`, and `` ` `` for the
  // backtick key itself. Turns them into <kbd> elements inside `parent`.
  function appendWithKeys(parent, text) {
    var pattern = /``\s?(.+?)\s?``|`([^`]+)`/g;
    var last = 0;
    var match;
    while ((match = pattern.exec(text)) !== null) {
      if (match.index > last) parent.appendChild(document.createTextNode(text.slice(last, match.index)));
      parent.appendChild(el('kbd', {}, match[1] !== undefined ? match[1] : match[2]));
      last = pattern.lastIndex;
    }
    if (last < text.length) parent.appendChild(document.createTextNode(text.slice(last)));
    return parent;
  }

  function renderDetails(info) {
    var details = el('details', {}, el('summary', {}, 'Details'));

    if (info.description) details.appendChild(el('p', {}, info.description));

    if (Array.isArray(info.features) && info.features.length) {
      var list = el('ul');
      info.features.forEach(function (feature) {
        list.appendChild(appendWithKeys(el('li'), String(feature)));
      });
      details.appendChild(el('h4', {}, 'Features'));
      details.appendChild(list);
    }

    if (Array.isArray(info.controls) && info.controls.length) {
      var body = el('tbody');
      info.controls.forEach(function (row) {
        body.appendChild(el('tr', {},
          el('th', { scope: 'row' }, String(row[0])),
          appendWithKeys(el('td'), String(row[1]))));
      });
      details.appendChild(el('h4', {}, 'Controls'));
      details.appendChild(el('table', { class: 'controls' }, body));
    }

    details.appendChild(el('h4', {}, 'Files'));
    details.appendChild(el('ul', { class: 'files' },
      el('li', {}, 'App image for M5Launcher: ' + formatBytes(info.app_size)),
      el('li', {}, 'Full image for flashing: ' + formatBytes(info.merged_size))));

    return details;
  }

  function renderCard(id, info) {
    var base = 'firmware/' + encodeURIComponent(id) + '/';
    var bust = '?v=' + encodeURIComponent(info.version);
    var card = el('article', { class: 'card' });

    if (info.screenshot) {
      card.appendChild(el('img', {
        class: 'shot',
        src: base + 'screenshot.png' + bust,
        alt: 'Screenshot of ' + info.name,
        loading: 'lazy'
      }));
    }

    var flash = el('esp-web-install-button', { manifest: base + 'manifest.json' + bust },
      el('button', { slot: 'activate', class: 'btn btn-secondary', type: 'button' }, 'Flash full image'),
      el('span', { slot: 'unsupported', class: 'unsupported' }, UNSUPPORTED_TEXT),
      el('span', { slot: 'not-allowed', class: 'unsupported' }, UNSUPPORTED_TEXT));

    card.appendChild(el('div', { class: 'card-body' },
      el('h3', {}, info.name),
      info.tagline ? el('p', { class: 'tagline' }, info.tagline) : null,
      el('p', { class: 'meta' },
        el('span', { class: 'version' }, info.version),
        ' · ',
        el('time', { datetime: info.date }, formatDate(info.date))),
      el('a', { class: 'btn btn-primary', href: base + encodeURIComponent(info.app_bin), download: info.app_bin },
        'Download for M5Launcher',
        el('span', { class: 'size' }, formatSize(info.app_size))),
      flash,
      el('p', { class: 'flash-warning' }, 'Replaces everything on the device, including M5Launcher'),
      renderDetails(info)));

    return card;
  }

  function renderError(id) {
    return el('article', { class: 'card card-error' },
      el('h3', {}, id),
      el('p', {}, 'Could not load this firmware’s details. Try reloading the page.'));
  }

  function load() {
    var container = document.getElementById('projects');

    fetchJson('projects.json').then(function (ids) {
      if (!Array.isArray(ids)) throw new Error('projects.json is not a list');
      if (!ids.length) {
        container.replaceChildren(el('p', { class: 'status' }, 'No firmware published yet.'));
        return;
      }
      // Load every project at once; one failure only affects its own card.
      return Promise.all(ids.map(function (id) {
        return fetchJson('firmware/' + encodeURIComponent(id) + '/info.json')
          .then(function (info) { return renderCard(id, info); })
          .catch(function () { return renderError(String(id)); });
      })).then(function (cards) {
        container.replaceChildren.apply(container, cards);
      });
    }).catch(function () {
      container.replaceChildren(el('p', { class: 'status' }, 'Could not load the firmware list. Try reloading the page.'));
    });
  }

  load();
})();
