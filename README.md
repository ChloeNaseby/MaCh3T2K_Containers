# MaCh3 T2K Containers

Dockerfiles and .def files for building core and T2K MaCh3 


# Requirements
- root permissions on build device (i.e. not a HPC cluster unless the sysadmin reeeaaaly trusts you)
- Docker
- Apptainer
- An ssh key registered on github.com/t2k-software AND another (or, more simply, the same key) for git.t2k.org such a key is assumed to reside at ~/.ssh/id_ed25519 please contact your working group convener (likely OA) if you don't have access to these
- An internet connection

# Usage

Choose one of the versions (only develop atm) and run `. build.sh`
If you encounter issues with ssh keys check the value passed to docker build in `build.sh` should be  `--ssh default=path_to_your_private_key`
If you run out of space during docker build you may need to set something other than /var/lib/docker as the tempdirectory please look up how to do this, it's not bad but not quick to describe

The end result should be both a docker image rocky9-T2KMaCh3 and a writable apptainer directory, you can use either as you wish, the apptainer is intended for use on HPC clusters without root permissions, you can copy it there with:

```
tar -czf t2k_mach3.tar.gz t2k_mach3/
scp t2k_mach3.tar.gz your_username@your_hpc:/path/you/want/it/to/go/to
```

then unpack the tarball on the cluster `tar -xzf t2k_mach3.tar.gz` there and you should be good to go, there's a helper script to open this apptainer directory `open_container.sh` but it amounts to

```
apptainer shell --writable t2k_mach3/
```

you may well want to bind some directory for your host filesystem, there is a /work/ directory included in the image so you can 

```
apptainer shell --writable -B/host_directory_name/:/work/ t2k_mach3/
```

it may be more convenient to have the same bind as the name in your host and in your container

```
mkdir t2k_mach3/host_directory
apptainer shell --writable -B/host_directory_name/:/host_directory_name/ t2k_mach3/
```

The code is contained in `/opt/` there is a setup script there `/opt/setup.sh` that sources the relevant setup scripts, most things can be run from `/opt/MaCh3_t2k/` this is deliberately a writable sandbox as you may want to do some MaCh3 development and for ease of use in getting updated inputs etc. if you don't want that you can change the build step that generates a apptainer image to not be a sandbox.


To keep the image reasonably light the full set of inputs for T2K are not included in the build process, it is usually easier to download them on the cluster, to do this you run `/opt/MaCh3_t2k/setup_inputs.sh --ND280 --SK` this will take a while to download but should get you all of the inputs you need to run fits etc.



Author:
Chloe Naseby c.naseby18@imperial.ac.uk

