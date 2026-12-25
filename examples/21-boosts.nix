{
  programs.zen-browser.profiles.default.boosts = {
    # The script adds an element, the CSS styles it.
    "example.com" = {
      css = ''
        html { background: #1e1e2e !important; color: #cdd6f4; }
        a { color: #89b4fa; }
        #loaded-at { opacity: 0.6; font-size: 0.8em; }
      '';
      js = ''
        const note = document.createElement("p");
        note.id = "loaded-at";
        note.textContent = "Loaded at " + new Date().toLocaleTimeString();
        document.body.append(note);
      '';
    };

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
        body { max-width: 900px; margin: auto; }
      '';
      js = ''
        for (const a of document.querySelectorAll(".titleline > a")) a.target = "_blank";
      '';
    };
  };
}
