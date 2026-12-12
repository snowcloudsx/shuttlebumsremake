class_name BuildInfo
## Which build this is. deploy_desktop.sh writes the real number (a UTC timestamp,
## YYYYMMDDHHMM) here just for the export and puts 0 back afterwards; 0 = a dev / editor run,
## which never auto-updates.

const VERSION := 0
