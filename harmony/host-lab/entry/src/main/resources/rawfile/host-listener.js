/*
 * M7A Host Lab document-start helper.
 *
 * Runs before bridge.js on https://sr.mihoyo.com/* only. It:
 *  - installs an idempotent window.message listener that receives the host's
 *    WebMessagePort ("__m7a_init_port__") and publishes window.__m7aPort;
 *  - defines window.m7frameChannel as a shim that caches captureFrame JSON
 *    messages by reqId (host polling fallback) and forwards them to the port;
 *  - exposes window.__m7aHost { frames, takeFrame, dropFrame } for the host.
 *
 * The port is optional for capture: bridge.captureFrame only needs
 * window.m7frameChannel.postMessage to exist, so capture still works via the
 * host's runJavaScript polling fallback if the port handshake did not happen.
 */
(function () {
  'use strict';

  if (window.__m7aHostInstalled) {
    return 'already-installed';
  }
  window.__m7aHostInstalled = true;

  var H = window.__m7aHost || (window.__m7aHost = {});
  if (!H.frames || typeof H.frames !== 'object') {
    H.frames = {};
  }
  if (!H.results || typeof H.results !== 'object') {
    H.results = {};
  }

  H.takeFrame = function (reqId) {
    var key = String(reqId);
    var msg = H.frames[key];
    if (msg === undefined || msg === null) {
      return null;
    }
    delete H.frames[key];
    return msg;
  };

  H.dropFrame = function (reqId) {
    delete H.frames[String(reqId)];
  };

  H.pruneFrames = function () {
    try {
      var keys = Object.keys(H.frames);
      while (keys.length > 8) {
        var key = keys.shift();
        delete H.frames[key];
      }
    } catch (ePrune) {}
  };

  // --- pointer/keyboard lock permission compatibility shim ---
  // ArkWeb reports navigator.permissions.query({name:'pointer-lock'|'keyboard-lock'})
  // as 'denied' even with ohos.permission.LOCK_WINDOW_CURSOR in the manifest
  // (verified on device 2026-12-20). The cloud page's lock-permission-store treats
  // 'granted'/'undefined' as OK and blocks entry with dialogs on 'denied'/'prompt'.
  // Automation uses synthetic DOM events, so this permission query is the gate.
  // Override only denied/prompt for these two names; pass everything else through.
  (function () {
    try {
      var perms = navigator && navigator.permissions;
      if (!perms || typeof perms.query !== 'function' || perms.__m7aLockQueryPatched) {
        return;
      }
      var nativeQuery = perms.query;
      var grantedStatus = function () {
        return {
          state: 'granted',
          onchange: null,
          addEventListener: function () {},
          removeEventListener: function () {},
          dispatchEvent: function () { return false; }
        };
      };
      perms.query = function (desc) {
        var name = desc && desc.name !== undefined && desc.name !== null ? String(desc.name) : '';
        if (name !== 'pointer-lock' && name !== 'keyboard-lock') {
          return nativeQuery.call(perms, desc);
        }
        var nativeResult;
        try {
          nativeResult = nativeQuery.call(perms, desc);
        } catch (eNative) {
          return Promise.resolve(grantedStatus());
        }
        return Promise.resolve(nativeResult).then(function (status) {
          var state = status && status.state !== undefined && status.state !== null ? String(status.state) : 'undefined';
          if (state === 'granted' || state === 'undefined') {
            return status;
          }
          return grantedStatus();
        }, function () {
          return grantedStatus();
        });
      };
      perms.__m7aLockQueryPatched = true;
    } catch (eShim) {}
  })();

  window.m7frameChannel = {
    postMessage: function (message) {
      try {
        if (typeof message === 'string') {
          var meta = null;
          try {
            meta = JSON.parse(message);
          } catch (eParse) {}
          if (meta && meta.reqId !== undefined && meta.reqId !== null) {
            H.frames[String(meta.reqId)] = message;
            H.pruneFrames();
          }
        }
      } catch (eStore) {}
      var port = window.__m7aPort;
      if (port) {
        try {
          port.postMessage(message);
        } catch (ePort) {}
      }
    }
  };

  window.addEventListener('message', function (ev) {
    if (!ev || ev.data !== '__m7a_init_port__' || !ev.ports || !ev.ports.length) {
      return;
    }
    var previous = window.__m7aPort;
    if (previous) {
      try {
        previous.close();
      } catch (eClose) {}
    }
    var port = ev.ports[0];
    window.__m7aPort = port;
    window.__m7probePort = port;
    try {
      port.onmessage = function (msg) {
        if (msg && msg.data === 'm7a-ping') {
          try {
            port.postMessage('m7a-pong');
          } catch (ePong) {}
        }
      };
    } catch (eOn) {}
    try {
      port.postMessage('port-ready');
    } catch (eReady) {}
  });

  return 'm7a-host-listener-installed';
})();
