#!/bin/bash
sudo docker build --ssh default=$HOME/.ssh/id_ed25519 -f rocky9.Dockerfile -t rocky9-T2KMaCh3 .
sudo apptainer build --sandbox --fix-perms t2k_mach3/ rocky9.def
sudo chown ${USER} -R t2k_mach3
sudo chgrp "$(id -gn)" -R t2k_mach3
