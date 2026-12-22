This forth is to be an added utilty for breadbin

Files added to breadbin:

breadbin
	forth/*
	src/bin/forth.s
	rootfs/bin/forth
	rootfs/home/user/forth/*
	added to Makefile run-forth, run-tforth


# update forth.html from forth.md
pandoc -s forth.md -o forth.html

