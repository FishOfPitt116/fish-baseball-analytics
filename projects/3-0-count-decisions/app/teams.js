// Jersey and trim colors by Statcast's team abbreviation.

const team = (name, jersey, trim) => ({ name, jersey, trim });

export const TEAMS = {
  ATH: team("Athletics", "#003831", "#efb21e"),
  ATL: team("Atlanta Braves", "#13274f", "#ce1141"),
  AZ: team("Arizona Diamondbacks", "#a71930", "#e3d4ad"),
  BAL: team("Baltimore Orioles", "#df4601", "#111111"),
  BOS: team("Boston Red Sox", "#bd3039", "#0c2340"),
  CHC: team("Chicago Cubs", "#0e3386", "#cc3433"),
  CIN: team("Cincinnati Reds", "#c6011f", "#ffffff"),
  CLE: team("Cleveland Guardians", "#00385d", "#e50022"),
  COL: team("Colorado Rockies", "#33006f", "#c4ced4"),
  CWS: team("Chicago White Sox", "#27251f", "#c4ced4"),
  DET: team("Detroit Tigers", "#0c2340", "#fa4616"),
  HOU: team("Houston Astros", "#002d62", "#eb6e1f"),
  KC: team("Kansas City Royals", "#004687", "#bd9b60"),
  LAA: team("Los Angeles Angels", "#ba0021", "#c4ced4"),
  LAD: team("Los Angeles Dodgers", "#005a9c", "#ffffff"),
  MIA: team("Miami Marlins", "#00a3e0", "#ef3340"),
  MIL: team("Milwaukee Brewers", "#12284b", "#ffc52f"),
  MIN: team("Minnesota Twins", "#002b5c", "#d31145"),
  NYM: team("New York Mets", "#002d72", "#ff5910"),
  NYY: team("New York Yankees", "#0c2340", "#c4ced4"),
  PHI: team("Philadelphia Phillies", "#e81828", "#002d72"),
  PIT: team("Pittsburgh Pirates", "#27251f", "#fdb827"),
  SD: team("San Diego Padres", "#2f241d", "#ffc425"),
  SEA: team("Seattle Mariners", "#0c2c56", "#00857c"),
  SF: team("San Francisco Giants", "#fd5a1e", "#27251f"),
  STL: team("St. Louis Cardinals", "#c41e3a", "#0c2340"),
  TB: team("Tampa Bay Rays", "#092c5c", "#8fbce6"),
  TEX: team("Texas Rangers", "#003278", "#c0111f"),
  TOR: team("Toronto Blue Jays", "#134a8e", "#e8291c"),
  WSH: team("Washington Nationals", "#ab0003", "#14225a"),
};

const UNKNOWN = team("", "#6b7280", "#c4ced4");

export const teamColors = (abbreviation) => TEAMS[abbreviation] ?? UNKNOWN;
