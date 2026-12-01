(() => {
  const shapes = {
    studio:'<path d="M3 10v4m4-8v12m5-16v20m5-16v12m4-8v4"/>',
    library:'<rect x="3" y="4" width="4" height="16" rx="1"/><path d="M10 4v16m4-15 4-1 4 15-4 1z"/>',
    chart:'<path d="M3.5 19.5h17M6 15v-4m6 4V5m6 10V8"/>',
    upload:'<path d="M12 15V3m-4.5 4.5L12 3l4.5 4.5M4 14v4.5A2.5 2.5 0 0 0 6.5 21h11a2.5 2.5 0 0 0 2.5-2.5V14"/>',
    tab:'<rect x="3" y="4.5" width="18" height="15" rx="2.2"/><path d="M6.5 9h11m-11 5.5h11M9.5 7.5v3m5 2v3"/>',
    pin:'<path d="m8.8 3.5 11.7 6.2-3.2 1.1-2.7 4.9-1 3.3-7.9-4.2 2.6-2.4 2.6-4.9zM9.5 17l-2.8 5"/>',
    target:'<circle cx="12" cy="12" r="8.8"/><circle cx="12" cy="12" r="4.7"/><circle cx="12" cy="12" r=".9"/>',
    edit:'<path d="m13.2 6.8 4 4m-12.4 8.4 4.6-.8L20 7.8a2.8 2.8 0 0 0-4-4L5.4 14.4z"/>',
    harddrive:'<path d="M5.5 6h13l3 9v3.5a1 1 0 0 1-1 1h-17a1 1 0 0 1-1-1V15zM3 15h18m-4 2h1"/>',
    chevronUpDown:'<path d="m8 9 4-4 4 4m-8 6 4 4 4-4"/>',
    tuning:'<path d="M4 6h7m4 0h5M4 12h2m5 0h9M4 18h9m5 0h2"/><circle cx="13" cy="6" r="2"/><circle cx="8.5" cy="12" r="2"/><circle cx="15.5" cy="18" r="2"/>',
    capo:'<path d="m5 17 8-13 4 2-8 13zm5-4 6 5 3-1M9 18l4 3"/>',
    tempo:'<path d="M5 20 10 4h4l5 16zM12 15l7-9M7 17h10"/>',
    more:'<circle cx="5" cy="12" r="1.15" fill="currentColor"/><circle cx="12" cy="12" r="1.15" fill="currentColor"/><circle cx="19" cy="12" r="1.15" fill="currentColor"/>',
    expand:'<path d="M9 4H4v5m11-5h5v5M4 15v5h5m11-5v5h-5"/>',
    shrink:'<path d="M4 9h5V4m6 0v5h5M4 15h5v5m6 0v-5h5"/>',
    note:'<path d="M6.5 3.5h11a2 2 0 0 1 2 2v11l-4 4h-9a2 2 0 0 1-2-2v-13a2 2 0 0 1 2-2zm3 5h6m-6 4h5m.5 8v-5h4.5"/>',
    noteMusic:'<path d="M10 17V6l9-2v11M10 9l9-2"/><ellipse cx="7.3" cy="17.7" rx="2.8" ry="2"/><ellipse cx="16.3" cy="15.7" rx="2.8" ry="2"/>',
    check:'<path d="m4.5 12 5 5 10-10"/>',close:'<path d="m6 6 12 12m0-12L6 18"/>',
    download:'<path d="M12 3v12m-4-4 4 4 4-4M4 16v3.5A1.5 1.5 0 0 0 5.5 21h13a1.5 1.5 0 0 0 1.5-1.5V16"/>',
    file:'<path d="M5 3h9l5 5v13H5zM14 3v6h5M8 14h8"/>'
  };
  window.FRIcon = name => '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24" width="20" height="20" fill="none" stroke="currentColor" stroke-width="1.65" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true">'+(shapes[name]||'')+'</svg>';
  document.querySelectorAll('[data-icon]').forEach(el=>el.innerHTML=FRIcon(el.dataset.icon));
})();
