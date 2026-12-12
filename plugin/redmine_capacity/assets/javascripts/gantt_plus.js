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

    // Left-hand task list, one row per task, aligned with the chart rows.
    var list = null;
    function renderList(tasks) {
      if (!list || !chart) return;
      var head = chart.config.header_height;
      var rowH = chart.options.bar_height + chart.options.padding;
      var grouped = tasks.some(function (t) { return t.is_group; });
      list.innerHTML = '';

      function cell(text, cls, title) {
        var c = document.createElement('span');
        c.className = 'gp-cell ' + cls;
        c.textContent = text;
        c.title = title == null ? text : title;
        return c;
      }

      var h = document.createElement('div');
      h.className = 'gp-row gp-head';
      h.style.height = head + 'px';
      h.appendChild(cell(labels.task || '', 'gp-c-name'));
      h.appendChild(cell(labels.assignee || '', 'gp-c-user'));
      h.appendChild(cell(labels.start || '', 'gp-c-date'));
      h.appendChild(cell(labels.due || '', 'gp-c-date'));
      list.appendChild(h);

      tasks.forEach(function (t) {
        var r = document.createElement('div');
        r.className = 'gp-row' + (t.is_group ? ' gp-group-row' : '');
        r.style.height = rowH + 'px';
        if (t.is_group) {
          r.appendChild(cell(t.name, 'gp-c-name', t.project));
          r.appendChild(cell('', 'gp-c-user'));
          r.appendChild(cell(t.start.slice(0, 10), 'gp-c-date'));
          r.appendChild(cell(t.end.slice(0, 10), 'gp-c-date'));
          r.style.cursor = 'pointer';
          r.addEventListener('click', function () { toggle(t.project_id); });
        } else {
          var name = document.createElement('span');
          name.className = 'gp-cell gp-c-name' + (grouped ? ' gp-indent' : '');
          var a = document.createElement('a');
          a.href = t.url;
          a.textContent = '#' + t.issue_id + ' ' + t.subject;
          a.title = t.subject;
          name.appendChild(a);
          r.appendChild(name);
          r.appendChild(cell(t.assignee || '', 'gp-c-user'));
          r.appendChild(cell(t.start_date, 'gp-c-date'));
          r.appendChild(cell(t.due_date, 'gp-c-date'));
        }
        list.appendChild(r);
      });
    }

    function redraw() {
      var tasks = visibleTasks();
      chart.refresh(tasks);
      renderList(tasks);
    }

    function toggle(projectId) {
      collapsed[projectId] = !collapsed[projectId];
      redraw();
    }

    // Reload from the server and redraw: shows what Redmine really saved (it may reschedule
    // following issues) and undoes a drag that was refused.
    function reload() {
      return fetchData().then(function (data) {
        all = data.tasks;
        if (chart) redraw();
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

        var wrap = document.createElement('div');
        wrap.className = 'gp-wrap';
        el.parentNode.insertBefore(wrap, el);
        list = document.createElement('div');
        list.className = 'gp-list';
        wrap.appendChild(list);
        wrap.appendChild(el);

        var V = Gantt.VIEW_MODE;
        var firstTasks = visibleTasks();
        chart = new Gantt(el, firstTasks, {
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
            if (task.is_group) toggle(task.project_id);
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
        // Frappe starts on the first listed mode; open on Week while keeping Day first in the menu.
        chart.change_view_mode('Week');
        renderList(firstTasks);
        window.gpGantt = chart;
      })
      .catch(function (e) {
        el.textContent = 'Error: ' + e;
      });
  }

  if (document.readyState === 'loading') document.addEventListener('DOMContentLoaded', init);
  else init();
})();
