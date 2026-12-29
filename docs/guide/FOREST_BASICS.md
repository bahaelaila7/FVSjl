# Introduction to forest terms

This page explains the forestry terms used in the tutorials. Terms with a dotted underline show an explanation when the pointer is placed on them.

## Stands and sample plots

Forest management is planned by stand rather than by individual tree. A [stand](GLOSSARY.md#stand) is an area of a few acres to a few hundred acres in which
trees and ground conditions are similar. FVS simulates one stand at a time and reports its results **per acre**.

Not every tree is measured. Instead, a small number of [sample plots](GLOSSARY.md#sample-plot) is laid out and the trees on them are measured. Each measured tree
represents several similar trees in the stand.

## Tree measurements

![A tree with its measurements: diameter at 4.5 feet, total height, and the part of the height that has living branches](tutorials/img/tree.svg)

- **[Diameter at breast height](GLOSSARY.md#dbh)** (DBH): the diameter of the trunk at 4.5 feet above the ground.
- **Height**: the distance from the ground to the tip.
- **[Crown ratio](GLOSSARY.md#crown-ratio)**: the share of the height that has living branches. The crown supplies the tree with energy, so a tree with a long crown grows better.

## Stand density

Most management decisions depend on the density of the stand. The number of trees alone does not describe it, because 300 seedlings fit under one large oak.
Density is therefore commonly expressed as [basal area](GLOSSARY.md#basal-area): the total cross-sectional area of all trunks at breast height, in square feet per acre.

| Basal area | Appearance of a conifer forest |
|---|---|
| 50 | open, sunlight on the ground, grass and shrubs |
| 100 | trees with room to grow |
| 200 | closed crowns, little light, few plants on the ground |
| 300 | very dense; weak trees die continuously |

## Development without management

Without treatment, most stands develop in a similar way:

1. A large number of small trees occupies the ground.
2. The crowns meet, and the trees compete for light, water and space.
3. Weaker trees die. **The number of trees decreases while the total wood volume continues to increase.**
4. After one or two centuries, a small number of large trees remains, together with dead trees.

The following pictures show this development with the four main measures of the stand:

<StandPlayer runs="grow:No treatment">

![The stand in 2125: fewer and much taller trees](tutorials/img/grow/11.svg)

</StandPlayer>

## Management

| Action | Purpose |
|---|---|
| **[Thinning](GLOSSARY.md#thinning)**: cutting some of the trees | more space and faster diameter growth for the remaining trees, less fuel, intermediate income |
| **[Clearcut](GLOSSARY.md#clearcut) and planting** | establishing a new stand of selected species |
| **[Prescribed fire](GLOSSARY.md#prescribed-fire)** | burning needles and branches in mild weather, which reduces the fuel available to a wildfire in severe weather |
| **No treatment** | often the best option, and the reference with which other plans are compared |

## Site quality

The same species may reach 100 feet in a valley and 50 feet on the ridge above it. Site quality is described by the [site index](GLOSSARY.md#site-index) or the
[habitat type](GLOSSARY.md#habitat-type). [Slope](GLOSSARY.md#slope), [aspect](GLOSSARY.md#aspect) and [elevation](GLOSSARY.md#elevation) also affect growth.

Forests and growth equations differ between regions. FVS provides a [variant](GLOSSARY.md#variant) for each region; select the one in which the stand is located.

## Capabilities and limitations of the model

FVS is based on measurements of many thousands of trees over decades. It predicts the **typical** development of similar stands and is well suited to comparing
alternative plans for the same stand. It is less suited to predicting the exact state of a specific acre in 2085, because future storms, insect outbreaks and dry years
are not known. For projections of a hundred years, interpret the trend rather than individual values.

**Next:** [First stand](tutorials/01-first-stand.md)
