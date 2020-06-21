#!/bin/bash

GUFM_OWNER_ADDRESS="owner-wget@gnu.org";
GUFM_SEND_FROM="wget-alpha@gnu.org";
GUFM_USER_AGENT="Mozilla/5.0 (X11; Linux x86_64;rv:42.0) Gecko/20100101 Firefox/42.0";

GUFM_LOG_FILE="/home/a/ams/hacks/gufm.log";
GUFM_DEBUG=1;

GUFM_ALLOWED_SENDERS_FILE="/home/a/ams/hacks/senders.gufm";

function l() {
 local timestamp;
 local host;

 [ "${GUFM_DEBUG}" == "1" ] || return 0;

 timestamp=`date`;
 host=${HOSTNAME:-"localhost"};

 echo "${timestamp} ${host} gufm:${FUNCNAME[1]}:${BASH_LINENO[0]} $*" >> "${GUFM_LOG_FILE}";
}

declare -A gufm_allowed_senders;

function gufm_is_allowed() {
 local sender="$1";
 local is_allowed="0";

 [ "${sender}" == "" ] && { l "empty sender"; return 0; }

 is_allowed=${gufm_allowed_senders["${sender}"]};
 [ "${is_allowed}" == "1" ] && { l "welcome '${sender}'"; return 0; }
 l "'${sender}' disallowed.";
 return 1;
}

function gufm_load_allowed() {
 local input="$1";

 [ -f "${input}" ] || return 1;

 while read; do
  gufm_allowed_senders["${REPLY}"]=1;
 done < <(cat "${input}");

 l "loaded ${#gufm_allowed_senders[*]} allowed addresses";
 [ ${#gufm_allowed_senders[*]} -lt  1 ] && { l "noone is allowed to send."; return 2; };

 return 0;
}

function gufm_not_allowed_detected() {
 local f="${1}";
 local url="${2}";
 local full_message="${3}";

 cat <<EOM | /usr/lib/sendmail -f ${GUFM_SEND_FROM} -oi -t 2>/dev/null
To: ${GUFM_OWNER_ADDRESS}
Cc: $f
From: ${GUFM_SEND_FROM}
Subject: Invalid URL sent to $f

The user, $f, has sent an invalid URL to the wget daemon.  The
URL will not be processed.  If this message is in error, please ask
<${GUFM_OWNER_ADDRESS}> to repair the script.  The URL sent was:
  $url

Below is the full message that the wget daemon script received.
`cat "${full_message}"`
EOM
}

function gufm_parse_from() {
 echo "${1}" | sed -e 's/^From: //';
}

function gufm_parse_url() {
 echo "${1}" | sed -e 's/^Subject:.* wget //';
}

gufm_load_allowed "${GUFM_ALLOWED_SENDERS_FILE}";

tmp_message=`mktemp`;
url="";
from="";
l "tmp_message: ${tmp_message}";
while read; do
 l "got: '${REPLY}'";
 echo "${REPLY}" >> "${tmp_message}";
 [ "${REPLY}" == "" ] && continue; # skip empty lines
 [[ ${REPLY} =~ ^[a-zA-Z\<\>/\.@:?=+]*$ ]] && continue; # allow only valid characters
 first_word=`echo "${REPLY}" | cut -f1 -d' '`;
 [[ "${first_word}" == "Reply-To:" ]] && from=`gufm_parse_from "${REPLY}"`;
 [ "${from}" == "" ] && [[ "${first_word}" == "From:" ]] && from=`gufm_parse_from "${REPLY}"`;
 [[ "${first_word}" == "Subject:" ]] && url=`gufm_parse_url "${REPLY}"`;
done;

[ "${url}" == "" ] && { l "cant parse url. exiting."; exit 1; };
[ "${from}" == "" ] && { l "cant find From: field. exiting."; exit 1; };

# gufm_validate_from "${from}" || exit 2;
# gufm_validate_url "${url}" || exit 3;

l "from: ${from}; url: ${url};"
gufm_is_allowed "${from}" || { gufm_not_allowed_detected "${from}" "${url}" "${tmp_message}"; exit 1; };

tmpfile=`mktemp`;
l "saving into '${tmpfile}'";
curl -k -L -X GET -H "User-Agent: ${GUFM_USER_AGENT}" -o "${tmpfile}" "${url}" 2>/dev/null;
l "curl rc=$?";

mime=`file -b --mime-type "${tmpfile}"`;
if ! [[ ${mime} =~ ^text ]]; then
 newtmpfile=`mktemp`;
 uuencode "${tmpfile}" "encoded_wget_file" > "${newtmpfile}";
 rm -f "${tmpfile}";
 tmpfile="${newtmpfile}";
 l "uuencoded into '${tmpfile}'";
fi;

cat <<EOM | /usr/lib/sendmail -f ${GUFM_SEND_FROM} -oi -t 2>/dev/null
To: ${from}
From: ${GUFM_SEND_FROM}
Reply-To: ${from}
Content-Type: text/plain; charset=us-ascii
Subject: wget: 1 files retrieved with wget $url

${url}

Please report bugs to ${GUFM_OWNER_ADDRESS}.


`cat "${tmpfile}"`

cheers,
gufm

EOM
l "sending back rc=$?";

rm -f "${tmpfile}" "${tmp_message}";

