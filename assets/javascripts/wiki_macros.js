// The wiki toolbar's Insert button: a menu of the macros listed by RedmineQbo::WikiMacros (qboWikiMacros)
(function () {
  const proto = window.jsToolBar && window.jsToolBar.prototype;
  if (!proto || !window.qboWikiMacros) return;

  // Which kind of text a textarea holds, for macros that only work in some (WikiMacros' fields)
  function fieldsOf(textarea) {
    const name = textarea.name || '';
    if (/^(global_)?issue_template\[/.test(name)) return ['issue', 'issue_template'];
    if (/^(issue|journal|(global_)?note_template)\[/.test(name)) return ['issue'];
    if (/^content\[/.test(name)) return ['wiki'];
    return [];
  }

  let closeMenu = null;

  proto.qboMacrosMenu = function () {
    if (closeMenu) return closeMenu(); // a second click on the button

    const toolbar = this;
    const button = this.toolNodes.qbo_macros;
    const fields = fieldsOf(this.textarea);
    const menu = $('<ul class="qbo-wiki-macros"></ul>');
    window.qboWikiMacros.macros.forEach(function (macro) {
      if (macro.fields && !fields.includes(macro.fields)) return;
      const item = $('<div></div>').append($('<span></span>').text(macro.label), $('<code></code>').text(macro.example));
      $('<li></li>').append(item).data('macro', macro).appendTo(menu);
    });

    const outside = function (event) {
      if (!menu[0].contains(event.target) && !button.contains(event.target)) closeMenu();
    };
    closeMenu = function () {
      closeMenu = null;
      document.removeEventListener('mousedown', outside, true);
      menu.remove();
    };
    document.addEventListener('mousedown', outside, true);

    $('body').append(menu);
    menu.menu({
      select: function (event, ui) {
        const macro = ui.item.data('macro');
        closeMenu();
        insert(toolbar, macro);
      }
    }).position({ my: 'left top', at: 'left bottom', of: button, collision: 'fit flip' });
    menu.on('keydown', function (event) {
      if (event.key !== 'Escape' && event.key !== 'Tab') return;
      event.preventDefault();
      event.stopPropagation();
      closeMenu();
      toolbar.textarea.focus();
    });
    menu.trigger('focus');
  };

  function insert(toolbar, macro) {
    if (macro.after) return toolbar.encloseSelection(macro.before, macro.after);

    // A whole macro goes after any selected text rather than around it
    const textarea = toolbar.textarea;
    textarea.setSelectionRange(textarea.selectionEnd, textarea.selectionEnd);
    toolbar.encloseSelection(macro.before);
  }

  // Before the help button, which stays last
  const elements = proto.elements;
  const help = elements.help;
  delete elements.help;
  elements.qbo_macros = {
    type: 'button',
    title: window.qboWikiMacros.title,
    fn: { wiki: function () { this.qboMacrosMenu(); } }
  };
  if (help) {
    elements.qbo_macros_space = { type: 'space' };
    elements.help = help;
  }
})();
