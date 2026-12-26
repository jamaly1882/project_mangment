{{flutter_js}}
{{flutter_build_config}}

/*
 * Flutter Web يسمّي أجزاء deferred loading بأسماء ثابتة مثل
 * main.dart.js_19.part.js. لذلك قد يحتفظ المتصفح بجزء قديم ويحمّل معه
 * main.dart.js جديدًا بعد النشر. نضيف معرّفًا واحدًا للنسخة إلى رابط
 * main.dart.js وروابط الأجزاء، ونحمّل flutter_bootstrap.js نفسه برابط جديد
 * من index.html. بهذا تبقى الملفات من نسخة واحدة حتى بعد عدة نشرات.
 */
(function () {
  var version = window.__AZAL_WEB_VERSION__;
  if (!version) {
    version = Date.now().toString(36) + '-' +
      Math.random().toString(36).slice(2);
    window.__AZAL_WEB_VERSION__ = version;
  }

  function withVersion(uri) {
    var value = String(uri);

    // لا نضيف استعلامًا إلى المصادر المدمجة داخل المتصفح.
    if (/^(data|blob):/.test(value)) {
      return value;
    }

    var hashAt = value.indexOf('#');
    var hash = hashAt === -1 ? '' : value.substring(hashAt);
    var base = hashAt === -1 ? value : value.substring(0, hashAt);
    var queryAt = base.indexOf('?');
    var path = queryAt === -1 ? base : base.substring(0, queryAt);
    var query = queryAt === -1 ? '' : base.substring(queryAt + 1);
    var params = [];

    if (query) {
      var parts = query.split('&');
      for (var i = 0; i < parts.length; i++) {
        // نستبدل أي إصدار قديم بدل إضافة أكثر من v.
        if (parts[i] && parts[i].indexOf('v=') !== 0) {
          params.push(parts[i]);
        }
      }
    }
    params.push('v=' + encodeURIComponent(version));
    return path + '?' + params.join('&') + hash;
  }

  // Hook الرسمي الذي يستخدمه dart2js عند تحميل مكتبة deferred.
  // نحتفظ بـ dart2jsRetry كما هو، ونضيف إصدار النسخة إليه.
  window.dartDeferredLibraryLoader = function (
    uri,
    successCallback,
    errorCallback
  ) {
    var script = document.createElement('script');
    script.type = 'text/javascript';

    try {
      script.src = withVersion(uri);
    } catch (error) {
      errorCallback(error);
      return;
    }

    script.addEventListener('load', function () {
      successCallback();
    }, false);
    script.addEventListener('error', function (event) {
      errorCallback(event);
    }, false);

    (document.body || document.head || document.documentElement)
      .appendChild(script);
  };

  var builds = _flutter.buildConfig && _flutter.buildConfig.builds;
  if (builds) {
    for (var i = 0; i < builds.length; i++) {
      var build = builds[i];
      // هذا المشروع يبني dart2js؛ لا نلمس مسارات Wasm إن أضيف لاحقًا.
      if (build.compileTarget !== 'dart2wasm') {
        build.mainJsPath = withVersion(build.mainJsPath || 'main.dart.js');
      }
    }
  }
})();

_flutter.loader.load();
