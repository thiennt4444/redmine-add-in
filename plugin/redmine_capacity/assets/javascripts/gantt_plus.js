(function () {
  function esc(s) {
    var d = document.createElement('div');
    d.textContent = s == null ? '' : String(s);
    return d.innerHTML;
  }

  function pad(n) { return n < 10 ? '0' + n : '' + n; }
  function isoDate(d) { return d.getFullYear() + '-' + pad(d.getMonth() + 1) + '-' + pad(d.getDate()); }

  function csrfToken() {
    var m = document.querySelector('meta[name="csrf-token"]');
    return m ? m.content : '';
  }

  function init() {
    var el = document.getElementById('gantt-plus');
    if (!el || typeof Gantt === 'undefined') return;
    var labels = JSON.parse(el.dataset.labels || '{}');
    var canEdit = el.dataset.canEdit === '1';
    var chart = null;
    var all = [];
    var collapsed = {}; // project_id => true

    function fetchData() {
      return fetch(el.dataset.url, { credentials: 'same-origin', headers: { Accept: 'application/json' } })
        .then(function (r) { return r.json(); });
    }

    // Frappe Gantt mutates the tasks it is given, so every render gets fresh copies.
    function visibleTasks() {
      var shown = {};
      var list = all.filter(function (t) {
        var keep = t.is_group || !collapsed[t.project_id];
        if (keep) shown[t.id] = true;
        return keep;
      });
      return JSON.parse(JSON.stringify(list)).map(function (t) {
        t.dependencies = (t.dependencies || []).filter(function (d) { return shown[d]; });
        if (t.is_group) t.name = (collapsed[t.project_id] ? '\u25B8 ' : '\u25BE ') + t.name;
        return t;
      });
    }

    // Reload from the server and redraw: shows what Redmine really saved (it may reschedule
    // following issues) and undoes a drag that was refused.
    function reload() {
      return fetchData().then(function (data) {
        all = data.tasks;
        if (chart) chart.refresh(visibleTasks());
      });
    }

    function saveDates(task, start, end) {
      if (task.is_group || !task.editable) {
        alert(el.dataset.readonlyMsg);
        return reload();
      }
      var url = el.dataset.updateUrl.replace(':id', task.issue_id);
      return fetch(url, {
        method: 'PATCH',
        credentials: 'same-origin',
        headers: {
          'Content-Type': 'application/json',
          Accept: 'application/json',
          'X-CSRF-Token': csrfToken()
        },
        body: JSON.stringify({ start_date: isoDate(start), due_date: isoDate(end), lock_version: task.lock_version })
      })
        .then(function (r) {
          return r.json().catch(function () { return {}; }).then(function (j) { return { ok: r.ok, body: j }; });
        })
        .then(function (res) {
          if (!res.ok) {
            var msg = (res.body.errors || [el.dataset.saveFailed]).join('\n');
            alert(msg);
          }
          return reload();
        })
        .catch(function () {
          alert(el.dataset.saveFailed);
          return reload();
        });
    }

    fetchData()
      .then(function (data) {
        if (!data.tasks.length) {
          el.textContent = el.dataset.empty;
          return;
        }
        if (data.truncated) {
          var note = document.createElement('p');
          note.className = 'warning';
          note.textContent = el.dataset.truncated;
          el.parentNode.insertBefore(note, el);
        }
        all = data.tasks;

        var V = Gantt.VIEW_MODE;
        chart = new Gantt(el, visibleTasks(), {
          view_mode: 'Week',
          view_modes: [V.DAY, V.WEEK, V.MONTH, V.YEAR],
          view_mode_select: true,
          today_button: true,
          readonly: !canEdit,
          readonly_progress: true,
          move_dependencies: false,
          snap_at: '1d',
          language: el.dataset.lang || 'en',
          bar_height: 24,
          on_date_change: saveDates,
          on_click: function (task) {
            if (!task.is_group) return;
            collapsed[task.project_id] = !collapsed[task.project_id];
            chart.refresh(visibleTasks());
          },
          popup: function (ctx) {
            var t = ctx.task;
            if (t.is_group) return false;
            ctx.set_title(esc(t.name));
            ctx.set_subtitle(esc(t.project));
            ctx.set_details(
              esc(labels.status) + ': ' + esc(t.status) + '<br>' +
              esc(labels.assignee) + ': ' + esc(t.assignee || '-') + '<br>' +
              esc(labels.start) + ': ' + esc(t.start_date) + '<br>' +
              esc(labels.due) + ': ' + esc(t.due_date) + '<br>' +
              esc(labels.done) + ': ' + esc(t.progress) + '%'
            );
            ctx.add_action(esc(el.dataset.open), function (task) { window.location = task.url; });
          }
        });
        window.gpGantt = chart;
      })
      .catch(function (e) {
        el.textContent = 'Error: ' + e;
      });
  }

  if (document.readyState === 'loading') document.addEventListener('DOMContentLoaded', init);
  else init();
})();
