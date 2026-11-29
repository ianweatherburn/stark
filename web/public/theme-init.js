// Applies the saved theme before the app loads, so the page never flashes the wrong colours.
// Kept in its own file because Stark's content security policy forbids inline scripts.
(function () {
  var choice = "auto";
  try {
    choice = localStorage.getItem("stark.theme") || "auto";
  } catch (e) {}
  var dark = choice === "dark" || (choice !== "light" && window.matchMedia("(prefers-color-scheme: dark)").matches);
  document.documentElement.classList.toggle("dark", dark);
  document.documentElement.style.colorScheme = dark ? "dark" : "light";
})();
