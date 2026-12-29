# Glossary

Definitions of the terms used in this guide and in the output of FVS. On the website and in the web app, terms with a dotted underline show their
definition when the pointer is placed on them or when they are reached with the Tab key.

**On this page:** [stand and inventory](#stand-and-inventory) · [tree measurements](#tree-measurements) · [stand density](#stand-density) · [site](#site) ·
[growth and mortality](#growth-and-mortality) · [harvest and planting](#harvest-and-planting) · [volume and value](#volume-and-value) · [fire and dead wood](#fire-and-dead-wood) ·
[insects and disease](#insects-and-disease) · [program](#program)

## Stand and inventory

### Stand
An area of forest that is uniform enough to be treated as one unit, with similar trees and similar ground. FVS simulates one stand at a time and gives its results per acre.

### Acre
The unit of area in FVS: 43,560 square feet, about three quarters of a soccer field, or 0.4 hectares.

### Inventory
*Also: cruise*

The measurement of a stand: the species, diameters and heights of its trees. It is the starting point of every run.

### Sample plot
*Also: plot, plots, sample plots, sample point*

A small area of the stand in which every tree is measured. A few plots represent the whole stand, so that not all trees have to be measured.

### Basal area factor
*Also: BAF, variable-radius plot, prism*

The constant of a sampling method in which trees are selected with a prism or gauge, and thick trees are counted from farther away. Each counted tree represents the same basal area per acre, the factor, for example 40 square feet.

### Tree record
*Also: tree records, tree list, treelist*

One line of the tree list: a measured tree and the number of trees per acre it represents. FVS simulates records, not individual trees, so values such as "2.5 trees" are normal.

### Species code
*Also: species codes*

A two-letter code for a tree species, such as DF for Douglas-fir. The same code can denote different species in different variants: LP is lodgepole pine in the Rocky Mountains and loblolly pine in the South.

### Forest type
The classification of a stand by the species that make up most of it. FVS determines it from the trees with the rules of the national forest inventory.

### Structural stage
*Also: structure class*

A classification of the structure of a stand, from a young, open stand to an old forest with several layers.

### Stand age
The age of the main trees in years. In most variants it is only used to label the output; FVS computes growth from the size of the trees, not from their age.

## Tree measurements

### DBH
*Also: diameter at breast height, diameter breast height*

Diameter at breast height: the diameter of a tree trunk, in inches, measured 4.5 feet above the ground. This height is easy to reach with a measuring tape and is the standard in forestry.

### Crown
The part of a tree that has living branches.

### Crown ratio
*Also: percent crown, live crown ratio*

The share of a tree's height that has living branches, in percent. A tree with a crown ratio of 60 has a large leaf area and grows well; at 20, growth is severely limited.

### Crown base height
*Also: crown base, canopy base height*

The height of the lowest living branches. When it is low, a surface fire can spread into the crowns.

### Crown width
The width of a tree's crown, in feet, seen from above.

### Conifer
*Also: conifers, softwood, softwoods*

A tree with needles and cones, such as pine, fir or spruce. In the timber trade it is called softwood.

### Broadleaved tree
*Also: hardwood, hardwoods, broadleaved trees*

A tree with flat leaves, such as oak, maple or aspen. In the timber trade it is called hardwood.

### Seedling
*Also: seedlings*

A very young tree, usually less than one inch in diameter.

### Regeneration
*Also: regen*

New young trees that were planted, grew from natural seed, or sprouted from stumps.

### Stump sprout
*Also: sprouts, stump sprouts, sprouting*

A new stem that grows from the stump of a cut or burnt tree. Many broadleaved trees and redwood produce sprouts; most conifers do not.

## Stand density

### Trees per acre
*Also: TPA*

The number of trees on one acre. This number alone does not describe density: 300 trees can be a thicket of saplings or a very dense old forest.

### Basal area
*Also: BA*

The total cross-sectional area of all trunks at breast height, in square feet per acre. It is the most common measure of stand density: 80 is fairly open, 200 is dense.

### Quadratic mean diameter
*Also: QMD*

The average diameter of the trees, in inches: the DBH of a tree with average basal area. Large trees have more influence than in an arithmetic mean.

### Stand density index
*Also: SDI*

A measure of density that takes both the number and the size of the trees into account, so that young and old stands can be compared. It is the number of trees of 10 inches in diameter that would give the same density.

### Maximum stand density index
*Also: maximum SDI, SDImax, maximum density*

The highest density that a type of forest can sustain. As a stand approaches it, trees die because light and water are insufficient for all of them.

### Crown competition factor
*Also: CCF*

The area that the crowns would cover if every tree had grown in the open, in percent of the ground area. Above 100, the trees compete for space.

### Canopy cover
*Also: crown cover*

The share of the ground that is covered by tree crowns, in percent, seen from above.

### Top height
*Also: dominant height*

The average height of the dominant trees: in FVS, the 40 trees per acre with the largest diameters. Thinning from below has little effect on it, so it is a good indicator of growth.

### Stocking
The degree to which trees use the available ground, compared with a fully occupied stand.

## Site

### Site index
*Also: site class*

A measure of site productivity: the height that dominant trees reach at a reference age, often 50 years. Trees grow faster on a site with an index of 80 than on a site with an index of 50.

### Habitat type
*Also: plant association, ecological unit, habitat types*

A classification of a site by its characteristic plants. In many western variants it affects growth and the maximum density of the stand.

### Slope
The steepness of the ground, in percent: 100 means a rise of one foot for each foot of horizontal distance.

### Aspect
The direction the ground faces, in degrees: 90 is east, 180 south, 270 west, and 0 or 360 north. It affects shade and moisture.

### Elevation
The height above sea level. FVS expects it in hundreds of feet: 36 means 3,600 feet.

## Growth and mortality

### Growth model
*Also: simulator, projection*

A program that predicts the development of trees from measurements of many trees over many years. It describes the typical development of similar stands, not the exact development of a particular one.

### Cycle
*Also: cycles, projection cycle, growth cycle*

One time step of a run, usually 10 years, or 5 in most eastern variants. In each cycle FVS simulates harvest, growth, mortality and regeneration, and then writes one line of results.

### Mortality
The death of trees from crowding, age, fire, insects or disease. In the summary it is the volume lost per acre and year.

### Accretion
The volume that the living trees add per acre and year.

### Mean annual increment
*Also: MAI*

The total wood volume a stand has produced, divided by its age. It increases, reaches a maximum and then decreases; many forests are harvested near the maximum.

### Calibration
The adjustment of the growth equations to the stand: FVS compares its predicted growth with the measured growth. It is carried out only if the tree list contains measured growth.

### Present net value
*Also: PNV, net present value*

The income of a plan minus its costs, with all amounts converted to their value at the start by means of an interest rate.

### Internal rate of return
*Also: IRR*

The interest rate at which the present net value of a plan is zero, that is, the interest that the investment earns.

### Soil expectation value
*Also: SEV, land expectation value*

The value of bare land if the same plan is repeated on it indefinitely. It allows plans of different length to be compared.

### Record tripling
*Also: tripling*

In the first cycles FVS divides each tree record into three with slightly different growth, because trees of the same size do not all grow at the same rate.

### Random number seed
*Also: random seed, seed*

The starting value of the series of random numbers. Runs with the same seed give the same results; other seeds show how much the results vary by chance.

## Harvest and planting

### Thinning
*Also: thin, thinned, thinnings*

Cutting some of the trees so that the remaining trees have more light, water and space.

### Thinning from below
*Also: thin from below, low thinning*

Cutting the smallest trees first. The large trees remain, and the average diameter increases immediately.

### Thinning from above
*Also: thin from above, crown thinning*

Cutting the largest trees first. It gives a higher immediate income and leaves the smaller trees to grow.

### Clearcut
*Also: clearcutting, clear cut*

Cutting all or nearly all trees of a stand at once, usually to establish a new one.

### Shelterwood
Cutting an old stand in several steps, so that the last large trees provide shade and seed for the young ones.

### Residual
*Also: residual stand, residual basal area*

The part of the stand that remains after a cut. "Thin to a residual basal area of 80" means cutting until a basal area of 80 remains.

### Cutting efficiency
*Also: efficiency*

The share of the selected trees that is actually cut. With 0.9, one in ten remains, which reflects practical conditions.

### Site preparation
*Also: site prep*

Work before planting, such as burning or scraping the ground, that exposes bare soil for seedlings.

### Rotation
The number of years from planting to the final harvest.

### Prescription
*Also: silvicultural prescription, treatment*

The management plan of a stand: what to cut, plant or burn, and when.

## Volume and value

### Cubic foot
*Also: cubic feet, cuft*

The unit of wood volume: a cube with sides of one foot.

### Board foot
*Also: board feet, bdft, Scribner*

The unit of sawn lumber: a board one foot long, one foot wide and one inch thick. A log rule, such as Scribner, gives the number of board feet that can be sawn from a log.

### Total volume
The wood of the trunks from the ground to the tip, in cubic feet per acre.

### Merchantable volume
*Also: merchantable, merch volume*

The part of the trunk that a mill can use: trees of sufficient diameter, without the stump and the thin top.

### Defect
The part of a trunk that cannot be used because it is rotten, broken or crooked, in percent.

### Present value
*Also: net present value, present net value, PNV*

The current value of future costs or revenues at a given interest rate.

### Carbon
About half of the weight of dry wood. FVS can report the amount in living trees, in dead wood and in wood products.

### Biomass
The dry weight of trees or their parts, in tons.

## Fire and dead wood

### Snag
*Also: snags*

A dead tree that is still standing. Snags provide habitat for birds and bats; over time they lose their tops and fall.

### Down wood
*Also: down woody debris, coarse woody debris*

Dead trunks and branches that lie on the ground.

### FFE

*Also: Fire and Fuels Extension*

The part of FVS that simulates fire. It tracks dead trees, fallen wood and litter, and computes the behavior of a fire and the trees it kills. It also computes the carbon in the stand.

### Fuel
*Also: fuels, surface fuel, fuel load*

Any material that can burn: needles on the ground, branches, logs, shrubs. It is given in tons per acre, by diameter class.

### Fuel model
*Also: fuel models*

One of a set of standard descriptions of the fuel on the ground. It determines the speed and intensity of a fire.

### Flame length
*Also: flame lengths*

The length of the flames, in feet, from the ground to their tip. Fires with flames of up to 4 feet can be fought with hand tools; above 11 feet a fire is out of control.

### Surface fire
A fire that burns on the ground, in needles, grass and branches.

### Crown fire
A fire that burns through the crowns of the trees and kills most of them.

### Torching index
The wind speed, in miles per hour, at which a surface fire would spread into the crowns. A low value indicates a high hazard.

### Crowning index
The wind speed, in miles per hour, at which a fire would spread from crown to crown. A low value indicates a high hazard.

### Prescribed fire
*Also: prescribed burn, controlled burn*

A fire that is set intentionally, in mild weather, to reduce fuel or prepare the ground.

### Salvage
The harvest of dead or dying trees while their wood can still be used.

### Slash
Branches, tops and other residues of a harvest.

## Insects and disease

### Bark beetle
*Also: bark beetles, mountain pine beetle, Douglas-fir beetle*

A small beetle that breeds under the bark. In large numbers, bark beetles kill entire groups of large trees.

### Defoliator
*Also: defoliators, defoliation, budworm, tussock moth*

An insect whose caterpillars eat needles or leaves. Defoliation reduces growth; after several years many trees die.

### Dwarf mistletoe
*Also: mistletoe*

A parasitic plant on the branches of conifers. It reduces growth and eventually kills the tree. The severity of infection is rated from 0 to 6.

### Root disease
*Also: root diseases, root rot*

Fungi that rot the roots and spread from tree to tree underground, which creates expanding gaps in the stand.

### Blister rust
*Also: white pine blister rust*

An introduced fungus that kills white pines. It requires currant bushes to spread.

### Outbreak
*Also: outbreaks*

A period in which an insect population is much larger than usual.

## Program

### FVS
*Also: Forest Vegetation Simulator*

The Forest Vegetation Simulator of the USDA Forest Service: a growth model used in the United States since the 1970s. FVSjl is a translation of it that gives the same values.

### Variant
*Also: variants*

A version of FVS for one region, with its own species and growth equations. FVSjl includes 24 variants, each with a two-letter code: IE is the Inland Empire, SN the South.

### Keyword
*Also: keywords, keyword file*

An instruction to FVS, such as THINBBA for a thinning. A keyword file is the list of instructions for a run.

### Extension
*Also: extensions*

A part of FVS for a special subject, such as fire, insects, climate or costs. It is active only if requested.

### Event monitor
The part of FVS that evaluates conditions during a run, for example to thin the stand when it becomes too dense.

### Landscape run
A run that projects several stands together, so that they can share a harvest target or influence each other.

### Summary table
*Also: summary statistics, .sum*

The main result of a run: one line per cycle with the number of trees, density, height, volume and removals.

### SVS
*Also: Stand Visualization System*

A program of the Forest Service that draws a stand from a list of its trees. FVS and FVSjl can write such lists; FVSjl can also draw them.

### FIA
*Also: Forest Inventory and Analysis, FIA plot, FIA plots*

The national forest inventory of the United States. Its plots are public and can be used as stands in FVS.

### Bare ground
*Also: bare-ground stand*

A stand without trees at the start of the run. Trees must be planted or seeded.
