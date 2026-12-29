# What the app must be able to do

A list of capabilities, so that nothing is missing that people can do in fvsOL, the web interface of the Forest Service. It says what a user can do, not how
fvsOL does it. “Other way” means: possible, but by a different route than a button of its own. “No” gives the reason.

Of 60 capabilities 52 are there, 5 are possible in another way, 3 are not.

| | Capability | | Where |
|---|---|---|---|
| | **Plans (runs)** | | |
| 1 | Make, name, copy, delete a plan; bring a deleted one back | yes | tabs above the plan, its menu |
| 2 | See the parts of a plan; switch off, move, change, remove, undo | yes | “What happens”, time line |
| 3 | Copy a part, keep it for other plans | yes | menu of the activity |
| 4 | Turn the plan into text and go on by hand | yes | Keyword file → Write by hand |
| 5 | Take a plan to another project | yes | menu of the plan |
| | **Stands** | | |
| 6 | Choose by name, region, group; paste a list of names | yes | Choose another stand |
| 7 | Several groups joined by “any” or “all” | other way | one group at a time; mark stands and give them a common group |
| 8 | Stands and plots of the FIA database (conditions, plots, subplots) | yes | list in Choose another stand |
| 9 | Several stands, repeats, weights | yes | same |
| 10 | Make groups, add and remove stands | yes | Stands |
| | **Time** | | |
| 11 | Last year, length of a step, common first year, extra years | yes | Years, tables and seedlings |
| | **What is done to the forest** | | |
| 12 | Thin from below, above, evenly, by diameter or height, by density index, cover, relative density | yes | Cut some trees |
| 13 | Clearcut, seed tree, shelterwood, selection by Q-factor, automatic thinning | yes | Harvest, Cut some trees |
| 14 | Cut by sample plot, marked trees, species preference and retention, smallest cut | yes | Cut some trees → More |
| 15 | Prune, fertilize, girdle or kill trees | yes | Plant and help trees grow; Storms, insects, disease |
| 16 | Plant, natural seedlings, sprouting, ingrowth | yes | Plant and help trees grow; Years, tables and seedlings |
| 17 | Site preparation (burned, scarified) | yes | with planting and seedlings |
| 18 | Prescribed fire, wildfire, piles, fuel treatment, salvage, wood left behind, fuels at the start | yes | Fire and dead wood |
| 19 | Mistletoe cuts, root disease and stump treatment | yes | Storms, insects, disease |
| 20 | Insects, blister rust, other parts of FVS | other way | Any keyword |
| | **When** | | |
| 21 | In a year, repeated, delayed | yes | each activity |
| 22 | When a condition is met: 11 ready ones and your own formula | yes | When needed |
| | **What the model assumes** | | |
| 23 | Growth, deaths, crowns, density limits, site, merchantable wood | yes | Change what the model assumes |
| 24 | Climate forecasts from a table | yes | The climate changes |
| 25 | Groups of species in every cut | yes | field “Species” |
| 26 | Groups of plots | other way | Any keyword (PTGROUP) |
| 27 | Costs and income | yes | Money |
| | **For experts** | | |
| 28 | Own variables and formulas (COMPUTE) | yes | Follow a number of your own |
| 29 | Any keyword with its fields, by name or by what it does | yes | Any keyword |
| 30 | Own keyword lines, also SQL; bring and save them (.kcp, .key, .yaml) | yes | Keyword lines, Bring a file |
| | **Run** | | |
| 31 | Runs by itself, in the background, with progress and stop | yes | |
| 32 | Several runs at a time | yes | start option `--workers` |
| 33 | Choose outputs, text report on or off | yes | Years, tables and seedlings |
| 34 | Management code, random number seed | yes | same |
| 35 | Shape of the plot in the pictures | other way | Any keyword (SVS) |
| 36 | Warnings and errors of a run | yes | above the numbers; marked in the text report |
| 37 | Growth equations written in R (Acadian, Adirondack) | no | separate R programs, not part of FVS |
| | **Results** | | |
| 38 | Every table; choose plans, stands, years, species | yes | All results → Tables |
| 39 | Rearranged table (pivot) | yes | same, Rearrange |
| 40 | Trees by species and size | yes | Trees by size |
| 41 | Own charts: lines, points, bars, stacked, boxes, density diagram | yes | Own chart |
| 42 | Titles, colors, axis limits, powers of ten, one chart for each; keep settings | yes | same |
| 43 | Copy or save a picture of a chart; tables as CSV or Excel | yes | menu of the chart, Save |
| 44 | Text report, database, all files | yes | Text report, Files |
| | **Pictures and map** | | |
| 45 | Two stands side by side, by year, before and after a cut, in a fire | yes | the plan itself |
| 46 | Look around and from above, dead and fallen trees | yes | Look around |
| 47 | Map of the stands colored by a result | yes | Stands → Map |
| 48 | Street or air photo below the map | no | it would tell a company where your stands are |
| | **Data** | | |
| 49 | Bring SQLite, Excel, zip, csv, tre; add or replace | yes | Stands → Bring a file |
| 50 | Take files from a folder on disk, without sending them through the browser | yes | start option `--files`; Stands → Bring a file |
| 51 | Choose stands from a very large database (FIA): region, state, county, group, names | yes | same; the database is read where it is |
| 52 | Choose stands on a map, by point, box or a line around them | yes | same, and Choose another stand → Map |
| 53 | Bring Access files (.accdb, .mdb) | no | the app has no reader for them; it says how to export to Excel |
| 54 | See, change, add and delete rows of every table | yes | Data tables |
| 55 | Bring a map | yes | drop a .geojson file |
| 56 | Example data, empty project | yes | Projects |
| | **Projects** | | |
| 57 | Make, open, rename, copy, delete, back up, bring back, make room | yes | Projects |
| 58 | Another folder for the projects | yes | start option `--projects` |
| 59 | Take chart settings to another project | other way | copy `library/charts.json` in the project folder |
| 60 | Help, glossary, keyword reference | yes | Help, Ctrl-K |
