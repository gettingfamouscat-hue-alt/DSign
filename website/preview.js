const filters = document.querySelectorAll("[data-pane]");
for (const button of filters) {
  button.addEventListener("click", () => {
    for (const filter of filters) {
      const active = filter === button;
      filter.setAttribute("aria-pressed", String(active));
      document.getElementById(filter.dataset.pane).hidden = !active;
    }
  });
}
