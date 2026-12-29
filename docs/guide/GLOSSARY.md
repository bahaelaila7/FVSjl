# Glossary

Plain explanations of the words used in this guide and in FVS's output. On the website, and in the web app, each explanation also appears when
you point at a word with a dotted line under it, or reach it with the Tab key.

**On this page:** [the stand](#the-stand) · [one tree](#one-tree) · [how crowded it is](#how-crowded-it-is) · [the site](#the-site) ·
[growth and death](#growth-and-death) · [cutting and planting](#cutting-and-planting) · [wood](#wood) · [fire and dead wood](#fire-and-dead-wood) ·
[insects and disease](#insects-and-disease) · [the program](#the-program)

## The stand

### Stand
A piece of forest that is alike enough to be treated as one: similar trees, similar ground. FVS works on one stand at a time and gives its results per acre.

### Acre
The unit of area in FVS: 43,560 square feet, about three quarters of a soccer field, or 0.4 hectares.

### Inventory
*Also: cruise*

The measurement of a stand: which trees stand there, how thick and how tall they are. It is where every run starts.

### Sample plot
*Also: plot, plots, sample plots, sample point*

A small piece of the stand in which every tree is measured. A few plots stand for the whole stand, so nobody has to measure all of it.

### Basal area factor
*Also: BAF, variable-radius plot, prism*

A way of choosing sample trees with a prism or gauge: thick trees are counted from farther away. Each counted tree then stands for the same basal area per acre, the factor, for example 40 square feet.

### Tree record
*Also: tree records, tree list, treelist*

One line of the tree list: a measured tree and the number of trees per acre it stands for. FVS grows records, not single trees, so "2.5 trees" is normal.

### Species code
*Also: species codes*

Two letters that name a tree species, such as DF for Douglas-fir. The same letters can mean another tree in another variant: LP is lodgepole pine in the Rocky Mountains and loblolly pine in the South.

### Forest type
The kind of forest a stand is, named after the trees that make up most of it. FVS works it out from the trees with the rules of the national forest inventory.

### Structural stage
*Also: structure class*

A label for how a stand is built up, from a young, open one to an old forest with several layers.

### Stand age
The age of the main trees in years. It only labels the output in most variants; FVS grows trees by their size, not by their age.

## One tree

### DBH
*Also: diameter at breast height, diameter breast height*

The thickness of a tree trunk, in inches, measured 4.5 feet above the ground. That is where a tape goes round the trunk most easily, so all foresters use it.

### Crown
The part of a tree that has living branches.

### Crown ratio
*Also: percent crown, live crown ratio*

How much of a tree's height has living branches, in percent. A tree with 60 has plenty of leaves and grows well; one with 20 has little left to grow with.

### Crown base height
*Also: crown base, canopy base height*

The height of the lowest living branches. When it is low, a fire on the ground can climb into the crowns.

### Crown width
How wide the crown of a tree is, in feet, seen from above.

### Conifer
*Also: conifers, softwood, softwoods*

A tree with needles and cones, such as pine, fir or spruce. The timber trade says softwood.

### Broadleaved tree
*Also: hardwood, hardwoods, broadleaved trees*

A tree with flat leaves, such as oak, maple or aspen. The timber trade says hardwood.

### Seedling
*Also: seedlings*

A very young tree, usually less than an inch thick.

### Regeneration
*Also: regen*

New young trees, whether planted, grown from seed that fell there, or sprouted from stumps.

### Stump sprout
*Also: sprouts, stump sprouts, sprouting*

A new stem that grows from the stump of a cut or burnt tree. Many broadleaved trees do it, and redwood; most conifers do not.

## How crowded it is

### Trees per acre
*Also: TPA*

The number of trees on one acre. On its own it says little: 300 can be a thicket of saplings or a very full old forest.

### Basal area
*Also: BA*

The area of all trunks per acre, in square feet, as if every tree were cut at breast height and you looked down on the stumps. The most used measure of how full a stand is: 80 is fairly open, 200 is dense.

### Quadratic mean diameter
*Also: QMD*

The average thickness of the trees, in inches: the DBH of a tree with average basal area. Thick trees count more than in a plain average.

### Stand density index
*Also: SDI*

A number for crowding that takes both the number and the size of the trees into account, so young and old stands can be compared. It tells how many trees 10 inches thick would be just as crowded.

### Maximum stand density index
*Also: maximum SDI, SDImax, maximum density*

The most crowding a kind of forest can bear. As a stand comes close to it, trees die because there is not enough light and water for all.

### Crown competition factor
*Also: CCF*

The ground the crowns would cover if every tree had grown in the open, in percent of the area. Above 100 the trees must share the room.

### Canopy cover
*Also: crown cover*

The share of the ground that lies under tree crowns, in percent, seen from above.

### Top height
*Also: dominant height*

The average height of the tallest trees: in FVS, the 40 thickest per acre. Thinning from below hardly changes it, so it shows growth well.

### Stocking
How well trees use the ground, compared with a full stand.

## The site

### Site index
*Also: site class*

How good the ground is for trees: the height that good trees reach at a set age, often 50 years. Where it is 80, trees grow faster than where it is 50.

### Habitat type
*Also: plant association, ecological unit, habitat types*

A name for a kind of growing place, told by the plants that live there. In many western variants it steers growth and the most crowding the stand can bear.

### Slope
How steep the ground is, in percent: 100 means it rises one foot for each foot you walk on the level.

### Aspect
The direction the ground faces, in degrees: 90 is east, 180 south, 270 west, and 0 or 360 north. Shade and moisture depend on it.

### Elevation
The height above sea level. FVS wants it in hundreds of feet: 36 means 3,600 feet.

## Growth and death

### Growth model
*Also: simulator, projection*

A program that works out how trees will change, from measurements of many trees over many years. It shows what usually happens in such stands, not what will happen in one of them.

### Cycle
*Also: cycles, projection cycle, growth cycle*

One step of a run, usually 10 years, or 5 in most eastern variants. In each step FVS cuts, grows, kills and adds trees, then writes a line of results.

### Mortality
Trees that die, from crowding, age, fire, insects or disease. In the summary it is the volume lost per acre and year.

### Accretion
The volume that the living trees add per acre and year.

### Mean annual increment
*Also: MAI*

All the wood a stand has made so far, divided by its age. It rises, peaks and falls; many forests are cut near the peak.

### Calibration
FVS compares its predicted growth with the growth you measured and adjusts itself to your stand. It happens only if the tree list has measured growth.

### Record tripling
*Also: tripling*

In the first cycles FVS splits each tree record in three, with slightly different growth, because trees of the same size do not all grow alike.

### Random number seed
*Also: random seed, seed*

The start of the series of random numbers. The same seed gives the same run; another one shows how much results vary by chance.

## Cutting and planting

### Thinning
*Also: thin, thinned, thinnings*

Cutting some of the trees so that those left have more light, water and room.

### Thinning from below
*Also: thin from below, low thinning*

Cutting the smallest trees first. The big ones stay and the average size goes up at once.

### Thinning from above
*Also: thin from above, crown thinning*

Cutting the largest trees first. It earns more now and leaves the smaller ones to grow.

### Clearcut
*Also: clearcutting, clear cut*

Cutting all or nearly all trees of a stand at once, usually to start a new one.

### Shelterwood
Cutting an old stand in steps, so that the last big trees give shade and seed to the young ones.

### Residual
*Also: residual stand, residual basal area*

What is left after a cut. "Thin to a residual basal area of 80" means: cut until 80 is left.

### Cutting efficiency
*Also: efficiency*

The share of the chosen trees that is really cut. With 0.9 one in ten stays, as happens in practice.

### Site preparation
*Also: site prep*

Work before planting, such as burning or scraping the ground, so that seedlings find bare soil.

### Rotation
The years from planting to the final cut.

### Prescription
*Also: silvicultural prescription, treatment*

The plan for a stand: what to cut, plant or burn, and when.

## Wood

### Cubic foot
*Also: cubic feet, cuft*

The unit of wood volume: a block one foot long, wide and high.

### Board foot
*Also: board feet, bdft, Scribner*

The unit of sawn lumber: a board one foot long, one foot wide and one inch thick. A log rule, such as Scribner, says how many board feet a log should give.

### Total volume
All the wood in the trunks from the ground to the tip, in cubic feet per acre.

### Merchantable volume
*Also: merchantable, merch volume*

The part of the trunk that a mill can use: from trees that are thick enough, without the stump and the thin top.

### Defect
The part of a trunk that cannot be used because it is rotten, broken or crooked, in percent.

### Present value
*Also: net present value, present net value, PNV*

What money earned or spent later is worth today, given an interest rate.

### Carbon
About half of the weight of dry wood. FVS can report how much of it stands in the trees, lies in dead wood, or is stored in products.

### Biomass
The dry weight of trees or their parts, in tons.

## Fire and dead wood

### Snag
*Also: snags*

A dead tree that is still standing. Birds and bats live in snags; in time they lose their tops and fall.

### Down wood
*Also: down woody debris, coarse woody debris*

Dead trunks and branches that lie on the ground.

### FFE

*Also: Fire and Fuels Extension*

The part of FVS that deals with fire. It keeps account of dead trees, fallen wood and litter, and works out how a fire would burn and which trees it
kills. It also counts the carbon in the stand.

### Fuel
*Also: fuels, surface fuel, fuel load*

Anything that can burn: needles on the ground, branches, logs, shrubs. It is given in tons per acre, by thickness.

### Fuel model
*Also: fuel models*

One of a set of standard descriptions of what lies on the ground. It decides how fast and how hot a fire burns.

### Flame length
*Also: flame lengths*

How long the flames are, in feet, from the ground to their tip. Up to 4 feet, people can fight a fire with hand tools; above 11 it is out of control.

### Surface fire
A fire that burns on the ground, in needles, grass and branches.

### Crown fire
A fire that burns through the crowns of the trees. It kills most of them.

### Torching index
The wind speed, in miles per hour, at which a fire on the ground would climb into the crowns. A low number means danger.

### Crowning index
The wind speed, in miles per hour, at which a fire would run from crown to crown. A low number means danger.

### Prescribed fire
*Also: prescribed burn, controlled burn*

A fire that people light on purpose, in mild weather, to remove fuel or prepare the ground.

### Salvage
Taking out dead or dying trees while their wood can still be used.

### Slash
Branches, tops and other leftovers of a cut.

## Insects and disease

### Bark beetle
*Also: bark beetles, mountain pine beetle, Douglas-fir beetle*

A small beetle that breeds under the bark. When there are many they kill whole groups of large trees.

### Defoliator
*Also: defoliators, defoliation, budworm, tussock moth*

An insect whose caterpillars eat needles or leaves. Trees grow less; after several years many die.

### Dwarf mistletoe
*Also: mistletoe*

A parasitic plant on the branches of conifers. It slows growth and in the end kills the tree. Its strength is rated from 0 to 6.

### Root disease
*Also: root diseases, root rot*

Fungi that rot the roots and spread from tree to tree underground, so that gaps form and grow.

### Blister rust
*Also: white pine blister rust*

A fungus from abroad that kills white pines. It needs currant bushes to spread.

### Outbreak
*Also: outbreaks*

A time in which there are far more insects than usual.

## The program

### FVS
*Also: Forest Vegetation Simulator*

The Forest Vegetation Simulator of the USDA Forest Service: a growth model used in the United States since the 1970s. FVSjl is a translation of it that gives the same numbers.

### Variant
*Also: variants*

A version of FVS for one region, with its own species and growth formulas. There are 24 here, each with a two-letter code: IE is the Inland Empire, SN the South.

### Keyword
*Also: keywords, keyword file*

An instruction to FVS, such as THINBBA for a thinning. A keyword file is the list of instructions for a run.

### Extension
*Also: extensions*

A part of FVS for a special subject, such as fire, insects, climate or costs. It only runs if you ask for it.

### Event monitor
The part of FVS that checks conditions while a run goes on: "if the stand gets too dense, thin it".

### Summary table
*Also: summary statistics, .sum*

The main result of a run: one line per cycle with the number of trees, density, height, volume, and what was cut.

### SVS
*Also: Stand Visualization System*

A program of the Forest Service that draws a stand from a list of its trees. FVS and FVSjl can write such lists; FVSjl can also draw them.

### FIA
*Also: Forest Inventory and Analysis, FIA plot, FIA plots*

The national forest inventory of the United States. Its plots are public and can be used as stands in FVS.

### Bare ground
*Also: bare-ground stand*

A stand without trees at the start. Something has to be planted or seeded.
