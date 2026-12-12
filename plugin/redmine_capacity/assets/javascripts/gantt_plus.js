(function () {
  function esc(s) {
    var d = document.createElement('div');
    d.textContent = s == null ? '' : String(s);
    return d.innerHTML;
  }

  function init() {
    var el = document.getElementById('gantt-plus');
    if (!el || typeof Gantt === 'undefined') return;
    var labels = JSON.parse(el.dataset.labels || '{}');

    fetch(el.dataset.url, { credentials: 'same-origin', headers: { Accept: 'application/json' } })
      .then(function (r) { return r.json(); })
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

        var all = data.tasks;
        var collapsed = {}; // project_id => true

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

        var V = Gantt.VIEW_MODE;
        var chart = new Gantt(el, visibleTasks(), {
          view_mode: 'Week',
          view_modes: [V.DAY, V.WEEK, V.MONTH, V.YEAR],
          view_mode_select: true,
          today_button: true,
          readonly: true,
          language: el.dataset.lang || 'en',
          bar_height: 24,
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
