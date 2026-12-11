library(reticulate)
library(sf)
library(lubridate)
library(dplyr)
library(here)

use_virtualenv("r-reticulate", required = TRUE)

#use_python("C:/Program Files/Python314/python.exe", required = TRUE) # first time
#py_install('Copernicusmarine')
#py_install("h5py")

bbox <- st_bbox(st_transform(study_area,crs  = 4326))

xmin <- bbox[[1]]
xmax <- bbox[[3]]
ymin <- bbox[[2]]
ymax<- bbox[[4]]
date_start <- "2015-01-01"
date_end <- "2024-12-01"
if(!file.exists(here("data","environmental_data","temp_sal_bottomt.nc"))){
cm <- import("copernicusmarine")
start <- as.POSIXct(date_start, format = "%Y-%m-%d")%>%
  format("%Y-%m-%dT%H:%M:%S")
end <- as.POSIXct(date_end, format = "%Y-%m-%d")%>%
  format("%Y-%m-%dT%H:%M:%S")
cm$login("acalonge", "faJAZ7h9X#K3#Bc")
cm$subset(
  dataset_id="cmems_mod_glo_phy_my_0.083deg_P1M-m",
  variables=c("so", "thetao", "bottomT"),
  minimum_longitude=xmin,
  maximum_longitude=xmax,
  minimum_latitude=ymin,
  maximum_latitude=ymax,
  start_datetime=start,
  end_datetime=end,
  minimum_depth=0.49402499198913574,
  maximum_depth=0.49402499198913574,
  output_directory= "data/environmental_data",
  output_filename="temp_sal_bottomt.nc",
  overwrite = TRUE)

} else{
tempsal <- terra::rast(here("data","environmental_data","temp_sal_bottomt.nc"))
}


# bathymetry --------------------------------------------------------------
# Bathymetry data is a bit different as it is coming from EMODnet
## general data handling
library(XML)
library(dplyr)
library(tidyr)
library(reshape2)
library(downloader)

library(raster)
library(sp)
library(mapdata)
library(ncdf4)
library(tiff)

if(!file.exists(here("data","environmental_data","bathy.tif"))){
  
  ifelse(!dir.exists(here("data","environmental_data", "bathy_sliced")), dir.create(here("data","environmental_data", "bathy_sliced")), FALSE)
  #xmin etc are described in 3_1
  stepsize <- 0.4
  number_of_slices <- ceiling((bbox[[3]]-bbox[[1]])/stepsize)
  for(i in 1:number_of_slices){
    beginslice <- bbox[[1]] + (i-1)*stepsize
    endslice <- bbox[[1]] + i*stepsize
    #We get an error because the file is too big, will split up in horizontal slices, and then merge together later 
    con <-paste0("https://ows.emodnet-bathymetry.eu/wcs?service=wcs&version=1.0.0&request=getcoverage&coverage=emodnet:mean&crs=EPSG:4326&BBOX=",beginslice,",",bbox[[2]],",",endslice,",",bbox[[4]],"&format=image/tiff&interpolation=nearest&resx=0.08333333&resy=0.08333333")
    nomfich <- here("data","environmental_data",paste0("bathy_sliced/","slice_",i, "img_.tiff"))
    download(con, nomfich, quiet = TRUE, mode = "wb")
    
  }
  
  
  #merge them together
  bathyrasters <- list()
  for(file in list.files(here("data","environmental_data","bathy_sliced"))){
    bathyrasters[[file]] <- terra::rast(here("data","environmental_data",paste0("bathy_sliced/",file))) 
  }
  #Put the different spatrasters together in a spatrastercollection
  bathy_coll <- sprc(bathyrasters)
  
  #Merge the spatrastercollection
  bathy <- merge(bathy_coll)
  bathy[bathy>0] <- NA
  tempsal <- terra::rast(here("data","environmental_data","temp_sal_bottomt.nc"))
  bathy <- terra::resample(bathy, tempsal[[1]])
  names(bathy) <-"bathy"
  writeRaster(bathy,here("data","environmental_data","bathy.tif"), overwrite=TRUE)
} else{
  cat("Bathymetry layer already exists")
  bathy <- terra::rast(here("data","environmental_data","bathy.tif"))
  bathy <- resample(bathy,tempsal[[1]])
}

if(!file.exists(here("data","environmental_data","q1_so.nc"))){
# Extract months from the temporal metadata
months <- lubridate::month(terra::time(tempsal))
# Select Q1 (January–March)
all_q1 <- tempsal[[which(months %in% 1:2)]]
# Select Q3 (July–September)
all_q3 <- tempsal[[which(months %in% 7:9)]]
split_variables <- c(rep(1,nlyr(all_q1)/3),rep(2,nlyr(all_q1)/3),rep(3,nlyr(all_q1)/3))
q1_so <- split(all_q1,split_variables)[[1]]%>%
  terra::mean()
q1_thetao <- split(all_q1,split_variables)[[2]]%>%
  terra::mean()
q1_bottomT <- split(all_q1,split_variables)[[3]]%>%
  terra::mean()
q3_so <- split(all_q3,split_variables)[[1]]%>%
  terra::mean()
q3_thetao <- split(all_q3,split_variables)[[2]]%>%
  terra::mean()
q3_bottomT <- split(all_q3,split_variables)[[3]]%>%
  terra::mean()
terra::writeCDF(q1_so, here("data","environmental_data","q1_so.nc"))
terra::writeCDF(q1_thetao, here("data","environmental_data","q1_thetao.nc"))
terra::writeCDF(q1_bottomT, here("data","environmental_data","q1_bottomT.nc"))
terra::writeCDF(q3_so, here("data","environmental_data","q3_so.nc"))
terra::writeCDF(q3_thetao, here("data","environmental_data","q3_thetao.nc"))
terra::writeCDF(q3_bottomT, here("data","environmental_data","q3_bottomT.nc"))
} else {
  q1_so <- terra::rast(here("data","environmental_data","q1_so.nc"))
  q1_thetao <- terra::rast(here("data","environmental_data","q1_thetao.nc"))
  q1_bottomT <- terra::rast(here("data","environmental_data","q1_bottomT.nc"))
  q3_so <- terra::rast(here("data","environmental_data","q3_so.nc"))
  q3_thetao <- terra::rast(here("data","environmental_data","q3_thetao.nc"))
  q3_bottomT <- terra::rast(here("data","environmental_data","q3_bottomT.nc"))
}


# Seabed habitat ----------------------------------------------------------

if(!file.exists(here("data","environmental_data","habitats_rast.tiff"))){
  library('rerddap')
  habitats_dataset_id <- "biology_8777_429f_a47a_d420"
  erddap_url <- "https://erddap.emodnet.eu/erddap/"
  # # get info on dataset
  habitats_info <- rerddap::info(datasetid = habitats_dataset_id, url = erddap_url) 
  # habitats_info
  #metadata of which habitat is which category
  # https://eunis.eea.europa.eu/habitats-code-browser-revised.jsp?expand=30000#level_30000
  # The categories of habitat
  # https://erddap.emodnet.eu/erddap/info/biology_8777_429f_a47a_d420/index.html
  # fetch dataset
  habitats_erddap <- 
    rerddap::griddap(datasetx = habitats_info, 
                     longitude = c(-12, 12), 
                     latitude = c(50, 62))
  
  # wrangle
  habitats <- 
    # retain the 'data' col
    habitats_erddap$data |>
    # make an sf obj
    mutate(lat = latitude, lon = longitude) |>
    st_as_sf(coords = c("lon", "lat"), crs = 4326) |>
    st_transform(crs = 3035) %>%
    mutate(longitude = st_coordinates(.)[,1],
           latitude = st_coordinates(.)[,2])
  
  
  
  
  ### ----habitats-rasterise-------------------------------------------------------
  habitats_vect <- terra::vect(habitats)  # terra's format for vector data
  
  
  habitats_rast <- 
    terra::rasterize(habitats_vect, 
                     r, 
                     field = "eusm_benthos_eunis2019ID")
  # To make it a categorical spatraster
  #the categories are the different found classes without NA
  unique_habitats <- sort(unique(habitats_vect$eusm_benthos_eunis2019ID))%>%na.omit()
  levels(habitats_rast) <- data.frame(id = unique_habitats, habitat = unique_habitats)
  terra::writeCDF(habitats_rast, here("data","environmental_data","habitats_rast.nc"), varname = "habitat", overwrite = TRUE)
  terra::writeRaster(habitats_rast, here("data","environmental_data","habitats_rast.tiff"), overwrite = TRUE)
  #todo: Change habitat to the correct names when we get this list
} else {
  habitats_rast <- terra::rast(here("data","environmental_data","habitats_rast.tiff"))
}


# Bottom salinity ---------------------------------------------------------

bottom_sal_path <- here(
  "data", "environmental_data", "sal_bottom_cmems_2.nc"
)

if (!file.exists(bottom_sal_path)) {
  
  cm <- reticulate::import("copernicusmarine")
  
  # Pass R parameters to Python
  py$xmin <- xmin
  py$xmax <- xmax
  py$ymin <- ymin
  py$ymax <- ymax
  py$date_start <- date_start
  py$date_end <- date_end
  py$output_path <- bottom_sal_path
  
  reticulate::py_run_string("
import copernicusmarine
import xarray as xr

# Access monthly salinity at all available depths
ds = copernicusmarine.open_dataset(
    dataset_id='cmems_mod_glo_phy_my_0.083deg_P1M-m',
    variables=['so'],
    minimum_longitude=xmin,
    maximum_longitude=xmax,
    minimum_latitude=ymin,
    maximum_latitude=ymax,
    start_datetime=date_start,
    end_datetime=date_end
)

# Extract salinity
so = ds['so'].sortby('depth')

# Reverse the depth dimension (deepest to shallowest)
so_reversed = so.isel(depth=slice(None, None, -1))

# Fill missing values using shallower valid values
so_filled = so_reversed.bfill(dim='depth')

# Extract the deepest valid salinity value
bottom_sal = so_filled.isel(depth=0, drop=True)

# Define variable name and metadata
bottom_sal = bottom_sal.rename('bottom_sal')

bottom_sal.attrs = so.attrs.copy()
bottom_sal.attrs['long_name'] = 'Sea floor salinity'
bottom_sal.attrs['processing_method'] = (
    'Deepest non-missing salinity value in each model water column'
)

# Save monthly bottom salinity to NetCDF
bottom_sal.to_netcdf(output_path)
")

}

library(terra)
library(lubridate)

## CALCULATE MEAN BOTTOM SALINITY

# Load monthly bottom salinity
bottom_sal <- rast(bottom_sal_path)

# Extract month from each raster layer
months <- month(time(bottom_sal))

# Q1: January-March across all years
q1_bottomS <- mean(
  bottom_sal[[which(months %in% c(1, 2, 3))]],
  na.rm = TRUE
)

# Q3: July-September across all years
q3_bottomS <- mean(
  bottom_sal[[which(months %in% c(7, 8, 9))]],
  na.rm = TRUE
)

# Rename layers
names(q1_bottomS) <- "q1_bottomS"
names(q3_bottomS) <- "q3_bottomS"
