{
  programs.zen-browser.profiles.default.boosts = {
    "www.youtube.com" = {
      name = "No distractions";
      zaps = [
        "grid-shelf-view-model:has(ytm-shorts-lockup-view-model)"
        "#related"
      ];
    };

    "en.wikipedia.org".focus = ["#content"];

    "news.ycombinator.com" = {
      css = ''
        body { max-width: 80ch; margin: auto; }
      '';
      js = ''
        for (const a of document.querySelectorAll(".titleline > a")) a.target = "_blank";
      '';
    };
  };
}
