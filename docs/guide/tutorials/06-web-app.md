# 6. Web app

**Objectives:** planning the management of a stand without writing files. **Time:** 15 minutes. **Prerequisites:** [an installation of FVSjl](../GETTING_STARTED.md).

The web app runs on your own computer. It uses the same model as the command line, and every plan can be saved as a keyword file.

## Step 1: open the app

```bash
fvsjl app
```

The browser opens with an example project. The first start takes several minutes. With Docker, use the command in [Docker](../DOCKER.md).

![A plan with one stand: the picture of the stand in 2055, the time line and four activities to start with](img/app/plan.jpg)

The picture shows the stand in the year selected on the time line. Move the time line or press the play button to see it grow. Terms with a dotted underline are explained when the pointer is placed on them.

## Step 2: add a treatment

Select **Take out small trees**. The change takes effect immediately:

![Settings of a thinning: year, share of the basal area that is cut](img/app/activity.jpg)

- **When:** in a given year, repeatedly, or when the stand meets a condition, for example when it is too dense.
- **How much:** the share of the basal area that is cut, or what remains.
- **FVS keywords:** the keywords that the app writes for this activity, with links to their description.

Close the settings with **Done**.

## Step 3: compare

The stand is now shown twice, without treatment and with your plan. Below the pictures, the app describes the difference in words and numbers:

![The stand left alone and with the plan, after the thinning of 2035](img/app/compare.jpg)

To move the thinning to another year, drag its pin on the time line. The switch next to the activity turns it off without deleting it. Further down, charts show the development of both variants:

![Charts of trees, average diameter, wood and carbon](img/app/charts.jpg)

**New plan** creates another plan for the same stand. The charts can also show several plans together.

## Step 4: use your own trees

Select **Stands** and drop a file on the page, for example `mine.csv` of the [next tutorial](07-own-inventory.md) or an Excel table:

![Import of a table: 62 trees on 5 plots with their species](img/app/import.jpg)

The app recognizes common column names and shows how it interprets the first rows. Enter the region, the year of the measurement and the plot size. For trees selected with a prism, enter the prism factor under **The ground, and how
the trees were chosen**. Then select **Bring the trees**.

Databases with many stands, such as those of the [national forest inventory](17-fia-stands.md), are opened with `fvsjl app --files FOLDER`. Their stands can be selected on a map:

![Selection of stands on a map](../../images/app-map.png)

**Map** on the page **Stands** shows where the stands of the project are. It shows the same stands as the list: the table, the search text and the filters chosen there also apply to the map. After a run, the points can be colored by results such as
the wood in the stand.

To run many stands together, select **Mark all** in the list and then **One plan for all**. The values shown are then the mean of the stands. If the stands were measured in different years, each first grows to the latest of these years, and the comparison begins there.

## Step 5: save the results

| Function | Location |
|---|---|
| All tables, user-defined charts, text report of FVS | **All tables, sizes and files**, below the charts |
| Keyword file of the plan | **Keyword file**, below the charts, or menu **Plan** |
| All results in one archive | menu **Plan**, **Save all results** |

The saved keyword file gives the same results on the command line and in FVS.

## Exercises

1. Add a wildfire twenty years after the thinning. Does the thinning reduce the losses?
2. Use the condition **When needed** to thin the stand whenever its basal area exceeds 150 square feet, and compare the result with [tutorial 5](05-rules.md).
3. Create a plan with **Harvest everything** and **Plant trees**.

**Next:** [Your own inventory](07-own-inventory.md)
