#!/bin/zsh
# share.sh: links the Mac app's files named in ios/shared.txt into the phone app. They are one copy: what is
# changed in one app changes in the other.
cd ${0:A:h}/..; from=../macos/Harbor/Sources/HarborUI; to=Sources/HarborPhone/Shared
mkdir -p $to; find $to -type l -delete
for f in ${(f)"$(grep -v '^#' shared.txt)"}; do
  [ -f $from/$f ] || { echo "not there: $f"; exit 1; }
  ln -s ../../../$from/$f $to/${f:t} || exit 1
done
echo "$(ls $to | wc -l | tr -d ' ') files shared"
