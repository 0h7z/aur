# Copyright (C) 2022-2026 Heptazhou <zhou@0h7z.com>
#
# This program is free software: you can redistribute it and/or modify
# it under the terms of the GNU Affero General Public License as
# published by the Free Software Foundation, version 3.
#
# This program is distributed in the hope that it will be useful,
# but WITHOUT ANY WARRANTY; without even the implied warranty of
# MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
# GNU Affero General Public License for more details.
#
# You should have received a copy of the GNU Affero General Public License
# along with this program.  If not, see <https://www.gnu.org/licenses/>.

using Exts
using TOML: TOML
using YAML: yaml

const COMPRESS = "zstdmt -18 -M1024M --long"
const NAME, MAIL = "Seele", "seele@0h7z.com"
const PACKAGER = "$NAME <$MAIL>"
const PUSH_NOP = "Everything up-to-date"
const PUSH_REJ = "error: failed to push some refs to"
const URL_AUR = "https://github.com/archlinux/aur" # https://aur.archlinux.org
const URL_DEB = "https://deb.debian.org/debian"

const ciname = Symbol ∘ first ∘ splitext ∘ basename
const cquote(s::SymOrStr)::String = "\$'$(escape(s, "'"))'"
const escape(s::SymOrStr, xs...; kw...) = escape_string(s, xs...; kw...)
const escape(sym::Symbol, xs...; kw...) = escape(string(sym), xs...; kw...)
const mirror = String[
	raw"https://mirror.alwyzon.net/archlinux/$repo/os/$arch" # AT # https://archlinux.org/mirrors/alwyzon.net/
	raw"https://mirror.freedif.org/archlinux/$repo/os/$arch" # SG # https://archlinux.org/mirrors/freedif.org/
	raw"https://mirrors.dotsrc.org/archlinux/$repo/os/$arch" # DK # https://archlinux.org/mirrors/dotsrc.org/
	raw"https://mirrors.kernel.org/archlinux/$repo/os/$arch" # US # https://archlinux.org/mirrors/kernel.org/
]
const header = [ # https://docs.github.com/actions/reference/workflows-and-actions/workflow-syntax
	:env => LDict(
		:BASHOPTS              => S"globstar",
		:FORCE_COLOR           => true,
		:JULIA_NUM_THREADS     => S"auto,auto",
		:JULIA_PKG_USE_CLI_GIT => true,
		:JULIA_PROJECT         => "@.",
	),
	:defaults => LDict(
		:run => S"{ shell: bash }",
	),
	:concurrency => LDict(
		:group => S"${{ github.workflow }}-${{ github.ref }}",
	),
]

const ACT_ARTIFACT(pat::SymOrStr) = LDict(
	S"uses" => S"actions/upload-artifact@v6",
	S"with" => LDict(S"compression-level" => 0, S"path" => pat),
)
const ACT_CHECKOUT(ref::SymOrStr) = ACT_CHECKOUT(
	S"path" => Symbol(ref),
	S"ref"  => Symbol(ref),
)
const ACT_CHECKOUT(xs::Pair...) = LDict(
	S"uses" => S"actions/checkout@v5",
	S"with" => ODict(S"persist-credentials" => false, xs...),
)
const ACT_GH(cmd::SymOrStr, envs::Pair...) = ACT_RUN(
	cmd, envs...,
	S"GH_REPO"  => S"${{ github.repository }}",
	S"GH_TOKEN" => S"${{ secrets.PAT }}",
)
const ACT_INIT(cmd::SymOrStr, envs::Pair...) = ACT_RUN("""
	uname -a
	mkdir ~/.ssh -p && cd /etc/pacman.d
	echo -e 'Server = $(mirror[1])' >> mirrorlist
	echo -e 'Server = $(mirror[2])' >> mirrorlist
	echo -e 'Server = $(mirror[3])' >> mirrorlist
	tac mirrorlist > mirrorlist~ && mv mirrorlist{~,} && cd /etc
	sed -r 's/^(COMPRESSZST)=.*/\\1=($COMPRESS)/' -i makepkg.conf
	sed -r 's/^#(MAKEFLAGS)=.*/\\1="-j`nproc`"/' -i makepkg.conf
	sed -r 's/^#(PACKAGER)=.*/\\1="$PACKAGER"/' -i makepkg.conf
	sed -r 's/^#(Color|VerbosePkgLists)\$/\\1/' -i pacman.conf
	pacman-key --init""", """
	pacman -Syu --color always --noconfirm git pacman-contrib
	git config --global color.ui always
	git config --global init.defaultbranch master
	git config --global log.date iso
	git config --global log.decorate short
	git config --global pull.rebase true
	git config --global safe.directory "*"
	sed -r 's/\\b(EUID)\\s*==\\s*0\\b/\\1 < -0/' -i /bin/makepkg
	makepkg --version""", cmd, envs...,
)
const ACT_INIT(pkg::Vector{String}) = ACT_INIT(
	Symbol(join(["pacman -Syy --color always --noconfirm"; pkg], " ")),
)
const ACT_PUSH(msg::SymOrStr...; m = cquote(join(msg, "\n"))) = ACT_RUN("""
	git version
	git config --global commit.gpgsign true
	git config --global gpg.format ssh
	git config --global user.email $MAIL
	git config --global user.name  $NAME
	git config --global user.signingkey ~/.ssh/id_ecdsa.pub
	echo '\${{ secrets.SSH_PUB }}'    > ~/.ssh/id_ecdsa.pub
	echo '\${{ secrets.SSH_KEY }}'    > ~/.ssh/id_ecdsa
	chmod 400 ~/.ssh/id*
	git add --all && git commit --allow-empty-message -m $m || true
	git fetch -qt; i=1; while true; do ((i++ < 05)) || exit 1
	git pull -ftp && git push |& tee /tmp/push
	grep $(cquote(PUSH_REJ)) /tmp/push -aw || break; sleep \$i; done
	git rev-parse HEAD | tee /tmp/head
	sha=`cat /tmp/head`; u=\${{ github.api_url }}/repos/\
	\${{ github.repository }}/commits/\$sha/comments
	grep $(cquote(PUSH_NOP)) /tmp/push -ax && exit
	echo @Heptazhou > /tmp/md
	echo '```s'    >> /tmp/md && git show --stat -w | tee -a /tmp/md
	echo '```'     >> /tmp/md && sed 's/\\x1b\\[[0-9;]*m//g' /tmp/md | jq -Rs \
	\$'{ body: . }' > /tmp/md.json
	echo \$u && curl -LX POST \
	 -H 'Authorization: token \${{ secrets.PAT }}' \
	 -d @/tmp/md.json \$u | jq -Cr \
	.html_url""" # https://docs.github.com/rest/commits/comments
)
const ACT_RUN(cmd::SymOrStr, envs::Pair...) = LDict(
	S"run" => cmd, S"env" => ODict(envs...),
)
const ACT_RUN(cmd::SymOrStr...) = ACT_RUN.([cmd...])
const ACT_RUN(cmd::SymOrStr) = LDict(S"run" => cmd)
const ACT_SYNC(pkgbase::SymOrStr) = ACT_RUN("""
	git version
	git config --global color.ui always
	git config --global log.date iso
	git config --global log.decorate short
	git remote -v
	git remote add  upstream $URL_AUR.git  -f -t $pkgbase
	git push origin upstream/$pkgbase:refs/heads/$pkgbase -f"""
)
const ACT_UPDT(::Val{:deb}, dict::AbstractDict, rel::SymOrStr) = ACT_RUN.(strip("""
	mkdir .github/packages/$pkg -p
	cd -- .github/packages/$pkg
	apt list -a $(join(src, " ")) 2> /dev/null || true
	apt-cache show $(join(src .* "/$rel", " ")) | tee package.txt
	deb=\$(cat package.txt | grep -Pom1 '^Version: \\K\\S+')
	pkg=\${deb/~rc/rc}; cd - && cd $pkg || exit 0
	ver=\$(cat PKGBUILD | grep -Po '^pkgver=\\K\\S+')
	rel=\$(cat PKGBUILD | grep -Po '^pkgrel=\\K\\S+')
	[[ \${ver} != \${pkg/[+-]*/} ]] && \
	rel=1 && ver="\${pkg/[+-]*/}" ||
	[[ \${deb} == \$(cat PKGBUILD | grep \
	-Po '^debver=\\K\\S+') ]] || ((rel++))
	sed -re "s/^(debver)=.+/\\1=\$deb/" -i PKGBUILD
	sed -re "s/^(pkgver)=.+/\\1=\$ver/" -i PKGBUILD
	sed -re "s/^(pkgrel)=.+/\\1=\$rel/" -i PKGBUILD
	updpkgsums && makepkg --printsrcinfo > .SRCINFO
	""") for (pkg::String, src::Vector{String}) ∈ dict
)
const ACT_UPDT(::Val{:py3}, min::IntOrStr, max::IntOrStr) = ACT_RUN(strip("""
	for x in {$min..$max}; do u=https://www.python.org/downloads/latest/python3.\$x/
	dir=\${GITHUB_WORKSPACE}; cd \$dir; echo; echo \$u; r="/python-3\$x\\K[^/]+"
	str=\$(curl -Io/dev/stderr -sw%{redirect_url} \$u | grep -Po \$r) || continue
	pkg=\${str/#/3.\$x.}; echo v\$pkg; cd python3\$x || continue
	ver=\$(cat PKGBUILD | grep -Po '^pkgver=\\K\\S+')
	rel=\$(cat PKGBUILD | grep -Po '^pkgrel=\\K\\S+')
	[[ \${ver} != \${pkg/[+-]*/} ]] && \
	rel=1 && ver="\${pkg/[+-]*/}" || continue
	sed -re "s/^(pkgver)=.+/\\1=\$ver/" -i PKGBUILD
	sed -re "s/^(pkgrel)=.+/\\1=\$rel/" -i PKGBUILD
	updpkgsums && makepkg --printsrcinfo > .SRCINFO
	done""")
)

const JOB_MAKE(pkgbases::Vector{String}, tag::SymOrStr) = LDict(
	S"container" => S"archlinux:base-devel",
	S"runs-on" => S"ubuntu-latest",
	S"steps" => [
		ACT_INIT(["github-cli"])
		ACT_CHECKOUT.(sort(pkgbases))
		ACT_RUN.([
			S"curl -LO https://github.com/0h7z/aur/raw/master/makepkg.patch"
			S"patch -d / -lp1 < makepkg.patch"
			map(pkgbase -> strip("""
			cd $pkgbase
			git rev-parse HEAD | tee ../head
			makepkg -si --noconfirm
			mv -vt .. *.pkg.tar.zst
			"""), pkgbases)
			S"ls -lav *.pkg.tar.zst"
		])
		ACT_ARTIFACT("*.pkg.tar.zst")
		ACT_GH("""
			gh version
			gh release delete \$GH_TAG --cleanup-tag -y || true
			gh release create \$GH_TAG *.pkg.tar.zst --target `cat head` \
			&& cat head""",
			S"GH_TAG" => Symbol(tag),
		)
	],
)
const JOB_MAKE(pkgbases::Vector{String}) = LDict(
	S"container" => S"archlinux:base-devel",
	S"runs-on" => S"ubuntu-latest",
	S"steps" => [
		ACT_INIT(["jq", "openssh"])
		ACT_CHECKOUT(
			S"persist-credentials" => true,
			S"token" => S"${{ secrets.PAT }}",
		)
		ACT_RUN.([
			S"patch -d / -lp1 < makepkg.patch"
			map(pkgbase -> strip("""
			cd $pkgbase
			updpkgsums
			makepkg --printsrcinfo > .SRCINFO
			git diff --patch-with-stat -w .
			"""), pkgbases)
		])
		ACT_PUSH("Update $(pkgbases[end])", "[skip ci]")
		ACT_RUN.([
			map(pkgbase -> strip("""
			cd $pkgbase
			git rev-parse HEAD | tee ../head
			makepkg -si --noconfirm
			mv -vt .. *.pkg.tar.zst
			"""), pkgbases)
			S"ls -lav *.pkg.tar.zst"
		])
		ACT_ARTIFACT("*.pkg.tar.zst")
		ACT_RUN.([
			map(m -> strip("""
			py=python3.$(m.match) && openssl -v
			ls -lav /lib/**/libssl.so* && echo
			\$py -V
			\$py -c "import  ssl; print( ssl)"
			\$py -c "import _ssl; print(_ssl)"
			ldd `\$py -c "import _ssl; print(_ssl.__file__)"`
			"""), eachmatch(r"^python3\K\d+$", pkgbases[end]))...,
		])
	],
)
const JOB_SYNC(pkgbase::String) = LDict(
	S"runs-on" => S"ubuntu-latest",
	S"steps" => [
		ACT_CHECKOUT(
			S"persist-credentials" => true,
			S"token" => S"${{ secrets.PAT }}",
		)
		ACT_SYNC(pkgbase)
	],
)
const JOB_UPDT(dict::AbstractDict) = LDict(
	S"container" => S"archlinux:base-devel",
	S"runs-on" => S"ubuntu-latest",
	S"steps" => [
		ACT_INIT(["apt", "debian-archive-keyring", "jq", "openssh", "openssl-3"])
		ACT_CHECKOUT(
			S"persist-credentials" => true,
			S"token" => S"${{ secrets.PAT }}",
		)
		ACT_RUN("""
			patch -d / -lp1  < makepkg.patch
			echo 'deb $URL_DEB unstable main' >> /etc/apt/sources.list
			echo 'deb $URL_DEB testing  main' >> /etc/apt/sources.list
			echo 'deb $URL_DEB stable   main' >> /etc/apt/sources.list
			sed  's/Retries "0"/Retries "3"/' -i /etc/apt/apt.conf
			apt update 2> /dev/null"""
		)
		ACT_UPDT(Val(:deb), dict[:deb]...)
		ACT_UPDT(Val(:py3), dict[:py3]...)
		ACT_PUSH("Update")
		ACT_RUN(S"openssl -v && echo && ls -lav /lib/**/libssl.so*")
	],
)

function makepkg(pkgbases::Vector{String}, v::String)::Int
	p = pkgbases[end]
	q = ".github/packages/$p/version.txt"
	mkpath(dirname(q))
	write(q, "$p-v$v", "\n")
	f = ".github/workflows/make-$p.yml"
	mkpath(dirname(f))
	write(f,
		yaml(header...), "\n",
		yaml(
			:name => ciname(f),
			:on => LDict(
				:workflow_dispatch => nothing,
				:push => LDict(
					:branches => ["master"],
					:paths    => [q],
				),
			),
			:jobs => LDict(
				:makepkg => JOB_MAKE(pkgbases, readchomp(q)),
			),
		),
	)
end
function makepkg(pkgbases::Vector{String})::Int
	p = pkgbases[end]
	f = ".github/workflows/test-$p.yml"
	mkpath(dirname(f))
	isdir(p) || return 0
	write(f,
		yaml(header...), "\n",
		yaml(
			:name => ciname(f),
			:on => LDict(
				:workflow_dispatch => nothing,
				:push => LDict(
					:branches => ["master"],
					:paths    => ["$p/**"],
				),
			),
			:jobs => LDict(
				:makepkg => JOB_MAKE(pkgbases),
			),
		),
	)
end
function syncpkg(pkgbases::Vector{String})::Int
	p = s::String -> isdigit(first(s)) ? Symbol(:_, s) : Symbol(s)
	f = ".github/workflows/repo-sync.yml"
	mkpath(dirname(f))
	write(f,
		yaml(header...), "\n",
		yaml(
			:name => ciname(f),
			:on => LDict(
				:workflow_dispatch => nothing,
				:push => LDict(
					:branches => ["master"],
					:paths    => [f],
				),
				:schedule => [LDict(:cron => "0 */4 * * *")],
			),
			:jobs => LDict(
				@. p(pkgbases) => JOB_SYNC(pkgbases)
			),
		),
	)
end
function updtpkg(dict::AbstractDict)::Int
	f = ".github/workflows/repo-updt.yml"
	mkpath(dirname(f))
	write(f,
		yaml(header...), "\n",
		yaml(
			:name => ciname(f),
			:on => LDict(
				:workflow_dispatch => nothing,
				:push => LDict(
					:branches => ["master"],
					:paths    => [f],
				),
				:schedule => [LDict(:cron => "0 */8 * * *")],
			),
			:jobs => LDict(
				:updtpkg => JOB_UPDT(dict),
			),
		),
	)
end

@kwdef struct PackageMeta
	make::Bool
	sync::Bool
	test::Bool
	version::String
end
Base.convert(::Type{PackageMeta}, xs::Tuple) = PackageMeta(xs...)

# [PRQ#75686] Deletion Request for glibc-linux4
# https://lists.archlinux.org/archives/list/aur-requests@lists.archlinux.org/thread/PZGC6QWQGSD4INVF7X4H2B5Y7XMESV3E/
# [PRQ#89524] Adoption Request for zramswap
# https://lists.archlinux.org/archives/list/aur-requests@lists.archlinux.org/thread/XLFEJTXGNLGEPBVC6OJW4VQGCTLZIUF2/

# https://aur.archlinux.org/packages
const pkg = ODict{Vector{String}, PackageMeta}(
	# [depends..., pkgbase]         => (m, s, t, ver-rel),
	["apt-zsh-completion"]          => (0, 1, 1, "5.9-1"),
	["conda-zsh-completion"]        => (0, 1, 0, "0.11-1"),
	["iraf-bin"]                    => (1, 1, 1, "2.18.2-1"),
	["libcurl-julia-bin"]           => (1, 1, 0, "1.11-1"),
	["locale-mul_zz"]               => (0, 1, 0, "2.0-3"),
	["mingw-w64-zlib-make", "nsis"] => (1, 0, 0, "3.13-2"),
	["mingw-w64-zlib-make"]         => (0, 0, 1, "1.4-1"),
	["python310"]                   => (1, 1, 1, "3.10.22-2"),
	["python311"]                   => (1, 1, 1, "3.11.18-2"),
	["python312"]                   => (1, 1, 1, "3.12.16-2"),
	["python313"]                   => (1, 1, 1, "3.13.18-2"),
	["python314"]                   => (0, 1, 0, "3.14.10-1"), # https://archlinux.org/packages/core/x86_64/python/
	["python315"]                   => (0, 1, 1, "3.15.2-1"),
	["python316"]                   => (0, 1, 1, "3.16.0a2-1"),
	["xgterm-bin"]                  => (0, 1, 0, "2.2-1"),
	["yay"]                         => (1, 1, 0, "13.1.0-1"),
	["zramswap"]                    => (0, 1, 1, "0.3.7-1"),
	# EOL
	["7-zip-full"]             => (0, 0, 0, "24.09-1"), # https://archlinux.org/packages/extra/x86_64/7zip/
	["glibc-linux4"]           => (0, 0, 0, "2.38-1"),  # [PRQ#75686] XD
	["mingw-w64-zlib", "nsis"] => (0, 1, 0, "3.11-1"),
	["wine-wow64"]             => (0, 0, 0, "10.10-1"), # https://archlinux.org/packages/extra/x86_64/wine/
	["wine64"]                 => (0, 0, 0, "10.6-1"),
)
for (k, v) ∈ pkg
	v.make && makepkg(k, v.version)
	v.test && makepkg(k)
end
syncpkg(sort!(reduce(∪, findall(v -> v.sync, pkg))))

# https://tracker.debian.org/
const deb = ODict{String, Vector{String}}(
	# (pkgbase)    => [provides...],
	("iraf-bin")   => ["iraf", "iraf-noao"],
	("xgterm-bin") => ["xgterm"],
	("zramswap")   => ["zram-tools"],
)
# https://devguide.python.org/versions/
const py3 = extrema(10:16)
# ACT_UPDT
updtpkg(ODict{Symbol, Vector}(
	(:deb) => [deb, :sid],
	(:py3) => [py3...],
))

for p ∈ filter!(isdir, readdir())
	q = "../AUR.$p"
	isdir("$q/.git") ? @info(p => q) : continue
	for f ∈ readdir(p)
		cp("$p/$f", "$q/$f", force = true)
	end
end

