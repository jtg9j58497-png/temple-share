"""Render the homepage locally, without login, app requests or real member data."""
import re
import tempfile
from functools import partial
from http.server import ThreadingHTTPServer, SimpleHTTPRequestHandler
from threading import Thread
from pathlib import Path
from selenium import webdriver

root = Path(__file__).resolve().parents[1]
pilot = root / "pilot"
html = (pilot / "connected-test.html").read_text()
layout = html[html.index("/* Resolve proportional desktop sizes"):html.index("/* Temporary, opt-in layout")]
pilot_html = html
html = re.sub(r"<script\b[^>]*>.*?</script>", "", html, flags=re.S)
html = html.replace("</body>", "<script>" + layout + "</script></body>")
# Simulate browsers that discard entire selector lists containing :has().
legacy = html.replace(":has(", ":unsupported-selector(").replace('type="image/webp"', 'type="image/unsupported"')
legacy = legacy.replace("image-set(", "unsupported-image-set(").replace("not (background:color-mix", "not (background:unsupported-mix")
legacy = legacy.replace(":is(.ts-why, .ts-guide)", ":unsupported-selector(.ts-why, .ts-guide)")
measure = """
const q = s => document.querySelector(s);
const box = s => q(s).getBoundingClientRect();
const logo = q('.ts-logo img');
const mark = q('.ts-logo');
const symbol = getComputedStyle(mark, '::after');
const action = q('.ts-cards button.action');
return {
 markWidth:mark.getBoundingClientRect().width, markHeight:mark.getBoundingClientRect().height,
 mastheadPadding:[parseFloat(getComputedStyle(q(".ts-masthead-inner")).paddingTop),parseFloat(getComputedStyle(q(".ts-masthead-inner")).paddingBottom)],
 lettering:logo.getBoundingClientRect().width, symbol:symbol.width, art:symbol.backgroundImage, horizon:getComputedStyle(mark).backgroundImage,
 rows:new Set(Array.from(document.querySelectorAll('nav button.navbtn'), b => b.offsetTop)).size,
 slots:Array.from(document.querySelectorAll('nav > .sr-only'), s => getComputedStyle(s).position),
 logo:logo.naturalWidth, png:logo.currentSrc.endsWith('temple-logo.png'),
 photo:getComputedStyle(q('.ts-hero-image'),'::before').backgroundImage.includes('entrance.jpg'),
 quoteColor:getComputedStyle(q('.ts-hero-quote p')).color,
 attributionColor:getComputedStyle(q('.ts-hero-quote a')).color,
 quoteSize:parseFloat(getComputedStyle(q('.ts-hero-quote p')).fontSize),
 quoteLines:Math.round(box('.ts-hero-quote p').height / parseFloat(getComputedStyle(q('.ts-hero-quote p')).lineHeight)),
 eyebrow:!!q('.ts-hero-eyebrow'),
 attributionSize:parseFloat(getComputedStyle(q('.ts-hero-quote a')).fontSize),
 fill:getComputedStyle(action).backgroundImage !== 'none',
 hero:box('.ts-hero').height, title:getComputedStyle(q('#home-title')).fontSize,
 edges:['nav button:first-of-type','nav button:last-of-type','.ts-hero','.ts-cards > :first-child','.ts-cards > :last-child'].map((sel,i) => [box(sel).left,box(sel).right]),
 why:box('.ts-why > summary').bottom, mode:q('.ts-home').dataset.fit || 'normal',
 cards:box('.ts-cards').bottom, intro:getComputedStyle(q('.ts-hero-intro')).fontSize,
 end:action.getBoundingClientRect().bottom,
 overflow:document.documentElement.scrollWidth-innerWidth,
 fits:box('.ts-hero-quote').bottom <= box('.ts-hero').bottom
};
"""
# Exercise the actual chat controls and badge CSS with a simulated RPC response.
# Do not contact Supabase or sign into any account from CI.
def chat_badge_fixture(source):
    styles = "\n".join(re.findall(r"<style\b[^>]*>.*?</style>", source, re.S))
    segments = [
        ("function openPhoneAlert()", "const email="),
        ("function standardizeNameCard(", "const unreadCardChats ="),
        ("const unreadCardChats =", "function addTakeBack("),
        ("function familySearchTools(", "function showVolunteerDownload("),
        ("function ordinanceBanner(", "function indexCardTrades("),
        ("const acceptedCardAckKey =", "function standardizeNameCard("),
        ("function syncCompletedBadge(", "async function loadOrdinances("),
        ("function showCardPartner(", "function addTradeReviewHint("),
        ("function addClaimChat(", "const confirmCardReturn"),
        ("let alertsLoad =", "// Count only offers addressed"),
    ]
    functions = "\n".join(source[source.index(a):source.index(b)] for a, b in segments)
    return """<!doctype html><html><head><meta charset="utf-8"><base href="../">""" + styles + """
      </head><body><nav class="ts-navigation"><button id="chat-alert-button">My Chats<span id="chat-alert-count" class="trade-request-count" hidden></span></button>
      <button id="settings-alert-button">Settings<span id="membership-alert-count" class="trade-request-count" hidden></span></button></nav>
      <span id="site-alert-announcement" role="status"></span>
      <button id="refresh-chat-alerts" hidden>Retry</button><p id="chat-alert-status"></p>
      <div id="ordinances"><div id="qa-card" class="name-card simplified-ordinance-card"></div></div>
      <div id="chat-alert-list" class="cards"></div>
      <script>
      const $ = id => document.getElementById(id);
      let page='messages', user={id:'qa-member'}, accountVersion=1, recovering=false, alertChat=null;
      let accountSignOutPending=false, privateAccessVersion=0, pdfAccessVersion=0;
      const check=x=>x;
      const entry={id:'qa-thread',partner_name:'Fictional partner',partner_ward:'Fictional Ward'};
      const messages=[{id:'qa-message',mine:false,message:'Fictional message',created_at:'2026-11-30T23:00:00Z',is_gratitude:false}];
      let unread=true, firstRead=false;
      let alertDestination='messages', alertItem=entry.id, navigation;
      const alertUrl=new URL(location.href);
      alertUrl.searchParams.set('alert','messages');
      alertUrl.searchParams.set('item',entry.id);
      function go(destination){page=destination; navigation=refreshAlerts(true);}
      const other={id:'other-qa-thread',partner_name:'Other fictional partner'};
      const db={rpc:async(name,args)=>{
        if(name==='get_temple_share_alerts') return {membership_requests:0,unread_chats:unread?[other,entry]:[other]};
        if(name==='get_claim_chat') {firstRead=true; return {claim_id:'qa-claim',partner_name:entry.partner_name,partner_ward:entry.partner_ward,can_write:true,can_thank:false,messages};}
        if(name==='mark_temple_share_chat_read') {if(args.p_message_ids.includes('qa-message')) unread=false; return {};}
        throw Error('Unexpected fixture RPC: '+name);
      }};
      function cancelConfirmations(){}
      """ + functions + """
      const done=result=>document.documentElement.dataset.qaResult=JSON.stringify(result);
      (async()=>{
        const verify=(condition,label)=>{if(!condition)throw Error(label)};
        const visible=el=>!!el&&!el.hidden&&getComputedStyle(el).display!=='none'&&el.getClientRects().length>0;
        verify(cardStatus('waiting','trade').textContent==='Awaiting Trade Request'&&cardStatus('waiting','activity').textContent==='Awaiting Volunteer','Trade offers and volunteer cards use distinct labels');
        const card=$('qa-card');
        card.style.width='300px';
        showCardPartner(card,'Shared by',entry);
        for (const tag of ['h3','h4']) {
          const sample=document.createElement('div');
          sample.className='cardline name-card';sample.style.width='285px';
          const name=document.createElement(tag);name.textContent='Mary Elizabeth Jones';
          const label=document.createElement('p');label.className='ordinance-label';label.textContent='Endowment';
          sample.append(name,label);
          showCardRelationship(sample,'great-great-grandmother','A long fictional sharer’s');
          const date=document.createElement('p');date.className='card-context';date.textContent='Shared yesterday';sample.append(date);
          $('ordinances').append(sample);
          simplifyOrdinanceCard(sample);
          const line=sample.querySelector('.card-relationship');
          verify(visible(line)&&label.previousElementSibling===name&&line.previousElementSibling===label,'Relationship below ordinance');
          verify(getComputedStyle(line).fontStyle==='italic'&&line.scrollWidth<=line.clientWidth+1&&!sample.querySelector('.card-more .card-relationship'),'Relationship fits and stays outside Details');
          sample.remove();
        }
        // Use real rendered cards with mixed title lengths and optional relationships.
        const alignment=document.createElement('div');
        alignment.className='name-card-grid';
        alignment.style.cssText='width:740px;max-width:none;grid-template-columns:repeat(2,minmax(0,1fr))';
        $('ordinances').append(alignment);
        for(const [i,name] of ['Short Name','A Much Longer Fictional Family Name With Several Extra Words','Another Short Name','Last Fictional Person'].entries()){
          const sample=document.createElement('div');sample.className='cardline name-card';
          const title=document.createElement('h3');title.textContent=name;
          const label=document.createElement('p');label.className='ordinance-label';label.textContent=i%2?'Baptism and Confirmation':'Endowment';
          sample.append(title,label,cardStatus('ready','activity'));
          if(i%2===0)showCardRelationship(sample,'aunt');
          simplifyOrdinanceCard(sample);
          alignment.append(sample);
        }
        alignOrdinanceRows(alignment);
        const labels=[...alignment.querySelectorAll(':scope > .name-card > .ordinance-label')];
        for(const i of [0,2]){
          const a=labels[i].getBoundingClientRect(),b=labels[i+1].getBoundingClientRect();
          verify(Math.abs(a.top-b.top)<=2&&Math.abs(a.height-b.height)<=2,'Colored ordinance boxes align across each row');
        }
        verify(alignment.querySelectorAll('.card-relationship').length===2&&alignment.querySelector('.card-relationship').textContent==='Your Aunt','Missing relationships stay absent; capitalization is consistent');
        alignment.style.gridTemplateColumns='1fr';
        alignOrdinanceRows(alignment);
        verify(labels.every(label=>!label.style.marginTop&&!label.style.minHeight),'One-column layout resets alignment spacing');
        alignment.remove();
        const download=document.createElement('button');
        download.className='prepare-pdf-card'; download.textContent='Download Card';
        const extra=document.createElement('button');extra.className='card-extra';extra.textContent='Return Card';
        card.append(download,extra);
        addClaimChat(card,entry,user.id);
        simplifyOrdinanceCard(card,false,true);
        const footer=card.querySelector('.card-footer'), info=card.querySelector('.card-more');
        verify(footer.firstElementChild===download && footer.lastElementChild===info && visible(info) && visible(download)&&download.classList.contains('primary-card-action')&&info.querySelector('summary').textContent.includes('More Options'),'One primary followed by More Options');
        const pdfCard=document.createElement('div');pdfCard.className='cardline name-card';pdfCard.style.width='300px';
        $('ordinances').append(pdfCard);
        const pdfRow=addPdfCardActions(pdfCard,{id:'fictional-pdf',deceased_name:'Fictional'},()=>true);
        const completion=document.createElement('button');completion.className='name-card-action pdf-completion-action';completion.textContent='Report Completion';let completionPressed=0;completion.onclick=()=>completionPressed++;pdfCard.append(completion);
        simplifyOrdinanceCard(pdfCard,false,true);
        verify(visible(completion)&&completion.classList.contains('secondary-card-action'),'PDF completion is directly accessible as a secondary action');completion.click();verify(completionPressed===1,'Existing completion handler is preserved');
        const downloadAction=pdfRow.querySelector('button'),viewAction=pdfCard.querySelector('.primary-card-action');
        const pdfMore=pdfCard.querySelector('.card-more-options');
        const minimumCardButton=matchMedia('(min-width:44rem) and (pointer:fine)').matches?38:44;
        verify(viewAction.textContent==='View / Print Card'&&visible(viewAction)&&!visible(downloadAction)&&downloadAction.textContent==='Download Card','View / Print is the PDF primary; download is secondary: '+JSON.stringify({view:viewAction?.textContent,viewVisible:visible(viewAction),download:downloadAction?.textContent,downloadVisible:visible(downloadAction),open:pdfMore?.open}));
        verify(viewAction.getBoundingClientRect().height>=minimumCardButton,'Readable PDF primary');
        pdfMore.querySelector('summary').click();
        verify(visible(downloadAction)&&downloadAction.getBoundingClientRect().height>=minimumCardButton,'Download remains available through More Options');
        pdfMore.querySelector('.card-close-top').click();
        const lightBlue=el=>{const s=getComputedStyle(el);return s.backgroundColor==='rgb(237, 244, 248)'&&s.backgroundImage==='none'&&s.color==='rgb(35, 75, 97)'};
        const darkPrimary=el=>{const s=getComputedStyle(el);return s.color==='rgb(255, 255, 255)'&&s.backgroundImage.includes('linear-gradient')};
        verify(darkPrimary(download)&&darkPrimary(viewAction)&&lightBlue(info.querySelector('summary')),'Dark primary and light blue secondary control: '+JSON.stringify([download,viewAction,info.querySelector('summary')].map(el=>({color:getComputedStyle(el).color,background:getComputedStyle(el).backgroundImage,fill:getComputedStyle(el).backgroundColor}))));
        pdfCard.remove();
        const original=$('qa-card').querySelector('.card-chat-badge');
        verify(original.hidden&&original.matches('button.card-read-message')&&original.textContent==='Read New Message','Direct unread action stays hidden before unread data');
        openPhoneAlert();
        await navigation;
        verify(page==='messages'&&alertDestination===null,'Phone notification routes to My Chats');
        const row=$('chat-alert-list').querySelector('[data-conversation-id="qa-thread"]');
        verify(row&&$('chat-alert-list').firstElementChild.dataset.conversationId===other.id,'Notification retains newest-first ordering and the target conversation');
        verify(!row.querySelector('details.claim-chat').open&&!firstRead,'Notification must not open or fetch the chat');
        verify(document.activeElement===row.querySelector('summary'),'Target summary receives focus');
        const badge=row.querySelector('.card-chat-badge'), main=$('chat-alert-count');
        verify(visible(original)&&visible(badge)&&visible(main),'Direct unread action, inbox badge and navigation count must be visible');
        const waitForDetails=async open=>{
          for(let i=0;i<40&&footer.classList.contains('options-active')!==open;i++)await new Promise(r=>setTimeout(r,25));
        };
        info.querySelector('summary').click();
        await waitForDetails(true);
        verify(visible(info)&&visible(original)&&visible(card.querySelector('.claim-chat'))&&!card.querySelector('.claim-chat').open&&!visible(download),'More Options keeps unread badge and closed Chat visible, hides primary');
        verify(unread&&!firstRead&&visible(badge)&&main.textContent==='2','Details preserves unread conversation');
        info.querySelector('.card-close-top').click();
        await waitForDetails(false);
        verify(visible(original)&&visible(download)&&visible(info)&&!firstRead,'Closing Details restores unread Chat and actions');
        verify(badge.textContent==='New Message'&&main.textContent==='2','Unread text and count');
        verify(getComputedStyle(badge).backgroundColor==='rgb(189, 74, 4)','Chats list badge must be orange');
        verify(row.querySelectorAll('.card-chat-badge').length===1,'One badge per chat');
        verify(badge.parentElement.matches('.chat-inbox-heading')&&!badge.closest('details'),'Inbox badge sits visibly beside the member name outside the disclosure');
        const readButton=row.querySelector('summary.chat-inbox-control');
        verify(readButton.children[0].textContent==='Read New Message'&&visible(readButton)&&readButton.classList.contains('chat-unread'),'Unread inbox offers one prominent Read New Message control');
        verify(['rgb(37, 75, 96)','rgb(28, 61, 80)'].includes(getComputedStyle(readButton).backgroundColor)&&getComputedStyle(readButton).color==='rgb(255, 255, 255)','Read New Message has the dark blue action color');
        verify(row.querySelectorAll('details.claim-chat > summary').length===1,'A conversation has one opener, not two');
        await refreshAlerts(true);
        verify(row===$('chat-alert-list').querySelector('[data-conversation-id="qa-thread"]')&&visible(badge)&&badge.isConnected,'Refreshing does not remove the header badge or mark unread chat as read');
        verify(readButton.children[0].textContent==='Read New Message','Refresh retains the unread button label');
        verify(unread&&!firstRead&&!row.querySelector('details.claim-chat').open,'Listing and refreshing leave the notified conversation unread');
        row.querySelector('summary').click();
        for(let n=0;n<60&&(main.textContent!=='1'||unread);n++)await new Promise(r=>setTimeout(r,50));
        verify(!main.hidden&&main.textContent==='1'&&original.hidden&&badge.hidden&&!unread,'Reading clears only the intended conversation badges');
        verify(readButton.children[0].textContent==='Chat'&&!readButton.classList.contains('chat-unread'),'Confirmed read restores Chat on the same control');
        verify($('chat-alert-list').querySelector('[data-conversation-id="other-qa-thread"] summary').children[0].textContent==='Read New Message','Other unread chat retains its action');
        verify(visible($('chat-alert-list').querySelector('[data-conversation-id="other-qa-thread"] .card-chat-badge')),'Other unread conversation remains visible');
        verify(row.isConnected,'Open chat stays visible after reading');
        verify(!visible(row.querySelector('.chat-recipient')),'Inbox recipient shown only once');
        const chat=card.querySelector('details.claim-chat');
        // Verify the direct unread opener uses the same chat, without an extra read on listing.
        unreadCardChats.add(entry.id); syncCardChatBadge(original);
        original.click();
        await waitForDetails(true);
        verify(chat.open&&document.activeElement===chat.querySelector('summary'),'Read New Message directly opens the existing chat');
        const tick=()=>new Promise(r=>setTimeout(r,25));
        for(let n=0;n<40&&!info.classList.contains('chat-open');n++)await tick();
        verify(!visible(download)&&visible(info)&&!visible(extra)&&visible(chat.querySelector('.chat-close-top')),'Chat hides competing actions and shows close');
        verify(visible(card.querySelector('.card-partner'))&&!visible(chat.querySelector('.chat-recipient')),'Keep one sender and ward');
        const draft=[...chat.querySelectorAll('textarea')].find(visible);
        verify(!!draft && visible(chat.querySelector('.chat-controls button')),'Message composer and Send visible');
        draft.value='Fictional draft';
        chat.querySelector('.chat-close-top').click();
        for(let n=0;n<40&&info.classList.contains('chat-open');n++)await tick();
        verify(!chat.open&&visible(info)&&visible(extra)&&draft.value==='Fictional draft','Closing chat restores options and keeps draft');
        info.querySelector('.card-close-top').click(); await waitForDetails(false);
        verify(footer.firstElementChild===download && download.getBoundingClientRect().bottom<=info.getBoundingClientRect().top+1,'Primary stays above More Options');
        const detailsClose=info.querySelector('.card-close-top'), detailsSummary=info.querySelector('summary');
        verify(!visible(detailsClose),'Card Details close only appears when expanded');
        detailsSummary.click();
        await waitForDetails(true);
        verify(visible(chat)&&!chat.open&&!visible(download)&&visible(extra),'More Options includes Chat and secondary actions');
        verify(visible(detailsClose)&&detailsClose.getAttribute('aria-label')==='Close More Options','Expanded More Options has accessible X');
        const closeBox=detailsClose.getBoundingClientRect(), summaryBox=detailsSummary.getBoundingClientRect();
        verify(closeBox.width>=44&&closeBox.height>=44&&closeBox.left>=summaryBox.left&&closeBox.right<=summaryBox.right+1&&closeBox.top>=summaryBox.top&&closeBox.bottom<=summaryBox.bottom+1,'Close X fits inside the open detail header');
        detailsClose.click();
        await waitForDetails(false);
        verify(!chat.open&&draft.value==='Fictional draft','Closing options preserves Chat and its draft');
        verify(!info.open&&!visible(detailsClose)&&document.activeElement===detailsSummary&&visible(download),'X closes details, restores focus and leaves card action intact');
        clearAlerts();
        verify($('chat-alert-list').children.length===0&&main.hidden,'Sign-out clears chat list and badge');
        unread=true; firstRead=false; page='home';
        go('messages'); await navigation;
        const desktop=$('chat-alert-list').querySelector('[data-conversation-id="qa-thread"]');
        verify(!desktop.querySelector('details').open&&!firstRead,'Opening My Chats from the menu leaves chat closed');
        verify(visible(desktop.querySelector('.chat-inbox-heading .card-chat-badge'))&&main.textContent==='2','Direct menu navigation shows the unread badge without opening Chat');
        verify(desktop.querySelector('summary').children[0].textContent==='Read New Message','Desktop menu opens inbox with explicit unread action');
        clearAlerts();
        for (const [status,own,held,label] of [
          ['invitation_sent',false,false,'Accept Invitation'],
          ['return_pending',true,false,'Review Return Request'],
          ['return_pending',true,true,'Review Return Request']
        ]) {
          const box=document.createElement('div');box.className='cardline name-card';box.style.width='300px';
          box.append(document.createElement('h3'));$('ordinances').append(box);
          const calls=[];
          const add=(text,rpc,args,q)=>{
            const btn=document.createElement('button');btn.className='name-card-action';btn.textContent=text;
            box.append(btn);calls.push({rpc,args,q});return btn;
          };
          const row={status,return_held_at:held,sharing_method:'familysearch'};
          addFamilySearchGuidance(box,{...row,sharing_method:'card'},own,!own,add);
          addFamilySearchGuidance(box,row,!own,own,add);
          verify(!calls.length,'No guidance actions for PDFs or the wrong role');
          addFamilySearchGuidance(box,row,own,!own,add);
          const panel=simplifyOrdinanceCard(box);
          verify(panel.firstElementChild.textContent===label&&!panel.open,'Collapsed guide '+label);
          panel.firstElementChild.click();
          const guide=panel.querySelector('.handoff-tools');
          verify(visible(guide)&&guide.querySelectorAll('.handoff-step').length===3&&[...guide.querySelectorAll('button')].every(btn=>btn.previousElementSibling.matches('.handoff-step'))&&guide.scrollWidth<=guide.clientWidth+1,'Narrow guide '+label);
          verify(calls.length===(own&&!held?2:1),'Correct number of actions');
          if (own) {
            const approve=calls[calls.length-1];
            verify(approve.q&&approve.args.p_safety_confirmed&&approve.args.p_decision==='approve','Explicit return confirmation');
            if (!held) verify(!calls[0].args.p_safety_confirmed&&calls[0].args.p_decision==='hold','Hold without approval');
          } else verify(calls[0].rpc==='accept_invitation'&&guide.textContent.includes('No email'),'Simulated invitation');
          panel.querySelector('.card-close-top').click();
          verify(!panel.open,'Close guide without taking action');box.remove();
        }
        // An accepted FamilySearch card explains the action immediately.
        const shareCard=document.createElement('div'); shareCard.className='cardline name-card';
        shareCard.style.width='300px';
        const title=document.createElement('h3');title.textContent='Fictional family name';
        const handoff=familySearchTools('fixture-card',()=>true);
        const confirm=document.createElement('button');confirm.className='name-card-action invitation-sent-action';confirm.textContent='I Shared the Name';
        shareCard.append(title,cardStatus('action','activity','Share Name via FamilySearch'),handoff,confirm);
        $('ordinances').append(shareCard);
        const disclosure=simplifyOrdinanceCard(shareCard,true);
        enableAcceptedCardGlow(shareCard,disclosure,user.id,'qa-accepted-familysearch');
        verify(shareCard.firstElementChild.textContent==='Share Name via FamilySearch','Orange band specifies the action');
        verify(disclosure.firstElementChild.textContent==='Share Name via FamilySearch','Directly named primary control');
        verify(shareCard.querySelector('.card-footer').lastElementChild===disclosure,'Primary action at bottom');
        verify(darkPrimary(disclosure.firstElementChild),'FamilySearch uses prominent primary action');
        verify(!visible(handoff)&&!visible(confirm)&&shareCard.classList.contains('accepted-card-glow'),'Closed card remains simple and glows');
        disclosure.firstElementChild.click();
        for(let n=0;n<40&&shareCard.classList.contains('accepted-card-glow');n++)await tick();
        verify(visible(handoff)&&visible(confirm)&&!shareCard.classList.contains('accepted-card-glow'),'Opening handoff reveals steps and acknowledges glow');
        const steps=[...handoff.querySelectorAll('button,a:not(.invitation-help-link)')];
        const sharingHelp=handoff.querySelector('.sharing-help');
        const helpLink=sharingHelp.querySelector('.invitation-help-link');
        verify(!sharingHelp.open&&!visible(helpLink)&&handoff.querySelectorAll('.handoff-step').length===3,'Three steps with optional help');
        verify(handoff.querySelectorAll('.pilot-stop').length===1&&visible(handoff.querySelector('.pilot-stop')),'One visible pilot warning');
        verify(steps.map(el=>el.textContent).join('|')==='Copy Email Address|Open FamilySearch|I Shared the Name','Ordered sharing controls');
        verify(steps.every((el,i)=>el.previousElementSibling.textContent.startsWith(['1.','2.','3.'][i])&&visible(el)&&el.scrollWidth<=el.clientWidth+1),'Controls follow their instructions and fit');
        sharingHelp.querySelector('summary').click();
        verify(!/pilot|test name|simulat|stop before/i.test(sharingHelp.textContent)&&sharingHelp.textContent.includes('tap Send')&&handoff.textContent.includes('Return here after you send'),'Permanent directions are separate from pilot warning');
        verify(visible(helpLink)&&visible(confirm)&&sharingHelp.querySelectorAll('li').length===4&&handoff.scrollWidth<=handoff.clientWidth+1,'Expanded help fits inside the card');
        sharingHelp.querySelector('summary').click();
        verify(!visible(helpLink)&&visible(confirm)&&disclosure.open,'Closing help keeps sharing open');
        const handoffClose=disclosure.querySelector('.card-close-top');
        verify(visible(handoffClose)&&handoffClose.getAttribute('aria-label')==='Close Share Name via FamilySearch','Handoff also has an explicit close X');
        handoffClose.click();
        verify(!disclosure.open&&!visible(confirm)&&document.activeElement===disclosure.firstElementChild,'Closing handoff does not confirm the name');
        const generic=document.createElement('div');generic.className='cardline name-card';
        const genericTitle=document.createElement('h3');genericTitle.textContent='Fictional generic card';
        const genericInfo=document.createElement('p');genericInfo.className='hint';genericInfo.textContent='More information';
        generic.append(genericTitle,genericInfo);$('ordinances').append(generic);
        const genericDisclosure=standardizeNameCard(generic);
        genericDisclosure.open=true;
        const genericClose=genericDisclosure.querySelector('.card-close-top');
        verify(visible(genericClose),'Standardized card details also have an X');
        genericClose.click();
        verify(!genericDisclosure.open&&document.activeElement===genericDisclosure.firstElementChild,'Generic close restores focus');
        // Deliberately shuffle stages; assert section titles, ordering and node identity.
        const sentCard=document.createElement('div');sentCard.className='cardline name-card';
        const sentTitle=document.createElement('h3');sentTitle.textContent='Fictional sent name';
        const sentStatus=cardStatus(ordinanceBanner({status:'invitation_sent'},true,null),'activity');
        sentCard.append(sentTitle,sentStatus);
        showCardPartner(sentCard,'Accepted by',entry);
        sentCard.append(familySearchTools('sent',()=>true,false,entry.partner_name));
        $('ordinances').append(sentCard);
        simplifyOrdinanceCard(sentCard);
        verify(sentCard.textContent.split(entry.partner_name).length===2&&!sentCard.querySelector('.card-more').textContent.includes(entry.partner_name),'Recipient only shown once');
        verify(sentCard.firstElementChild===sentStatus&&sentStatus.textContent==='Invitation Sent','Invitation Sent is the top status banner');
        verify(sentStatus.classList.contains('banner-invitation-sent')&&getComputedStyle(sentStatus).backgroundColor==='rgb(32, 89, 133)','Invitation Sent receives a blue full-width band');
        const doneCard=document.createElement('div'); doneCard.className='cardline name-card';doneCard.style.width='300px';
        const doneTitle=document.createElement('h3');doneTitle.textContent='Fictional completed name';
        const doneBanner=cardStatus('completed');doneCard.append(doneTitle,doneBanner);
        $('ordinances').append(doneCard);simplifyOrdinanceCard(doneCard);
        const elements=[...doneBanner.children], label=elements[1], bannerBox=doneBanner.getBoundingClientRect(), labelBox=label.getBoundingClientRect();
        verify(elements.length===3&&elements.map(el=>el.tagName.toLowerCase()).join(',')==='svg,span,svg'&&label.textContent==='COMPLETED','Completed banner has one star on either side and uppercase wording');
        verify(getComputedStyle(elements[0]).fill==='rgb(255, 255, 255)'&&getComputedStyle(elements[2]).fill==='rgb(255, 255, 255)'&&labelBox.left-elements[0].getBoundingClientRect().right>=8&&elements[2].getBoundingClientRect().left-labelBox.right>=8,'White stars have comfortable spacing from the text');
        verify(elements.filter(el=>el.tagName.toLowerCase()==='svg').every(star=>{const b=star.getBoundingClientRect();return Math.abs((b.top+b.bottom-labelBox.top-labelBox.bottom)/2)<1&&b.left>=bannerBox.left&&b.right<=bannerBox.right;}),'Completed stars align vertically and fit within the banner');
        verify(parseFloat(getComputedStyle(label).fontSize)>parseFloat(getComputedStyle(doneTitle).fontSize)&&Number(getComputedStyle(label).fontWeight)>=550,'Completed title is slightly larger than the family name and more prominent');
        verify(getComputedStyle(doneCard).borderTopWidth==='6px'&&getComputedStyle(sentCard).borderTopWidth==='3px','Only completed cards have double-thickness borders: '+JSON.stringify({completed:getComputedStyle(doneCard).borderTopWidth,normal:getComputedStyle(sentCard).borderTopWidth,classes:doneCard.className}));
        doneCard.remove();
        verify(eligibleOrdinanceArchive({status:'reported_complete',contributor_id:user.id},user.id)&&eligibleOrdinanceArchive({status:'withdrawn',contributor_id:user.id},user.id),'Terminal owner cards may archive');
        for(const status of ['available','awaiting_invitation','invitation_sent','ready_to_perform','return_pending','draft']) verify(!eligibleOrdinanceArchive({status,contributor_id:user.id},user.id),'Active card remains visible '+status);
        verify(!eligibleOrdinanceArchive({status:'reported_complete',contributor_id:'other'},user.id)&&!eligibleOrdinanceArchive({status:'reported_complete',contributor_id:user.id,return_held_at:'held'},user.id),'Unauthorized and held cards cannot archive');
        verify(eligibleExchangeArchive({status:'closed'})&&eligibleExchangeArchive({status:'accepted',both_complete:true})&&!eligibleExchangeArchive({status:'pending'})&&!eligibleExchangeArchive({status:'accepted',both_complete:false}),'Only inactive exchanges archive');
        const archiveRoot=document.createElement('div'); $('ordinances').append(archiveRoot);
        const archivedItem=document.createElement('div');archivedItem.className='name-card';archivedItem.dataset.cardId='archived-fictional';
        groupArchivedCards(archiveRoot,[archivedItem]);
        let archivedGroup=archiveRoot.querySelector('.archive-cards');
        verify(!archivedGroup.open&&!visible(archivedItem)&&archivedGroup.querySelector('.name-card')===archivedItem,'Archived card is retained and collapsed');
        archivedGroup.querySelector('summary').click();
        verify(archivedGroup.open&&visible(archivedItem),'Archived history is accessible');
        archivedGroup.querySelector('.card-close-top').click();
        verify(!archivedGroup.open,'Archived history closes');
        groupArchivedCards(archiveRoot,[archivedItem],'archived-fictional');
        verify(archiveRoot.lastElementChild.open&&visible(archivedItem),'Exact notification target can reveal archive');
        archiveRoot.remove();
        const staged=document.createElement('div'); staged.style.width='320px'; $('ordinances').append(staged);
        let cardSerial=0;
        const makeCard=(status,view,method='familysearch')=>{
          const item=document.createElement('div');
          item.dataset.cardStage=ordinanceStage({status,sharing_method:method},view);
          item.dataset.cardId='fictional-'+(++cardSerial);
          item.className='name-card'; return item;
        };
        const sent=makeCard('invitation_sent','activity'), ready=makeCard('ready_to_perform','activity');
        const waiting=makeCard('available','activity'), needed=makeCard('awaiting_invitation','activity');
        const returned=makeCard('return_pending','activity'), complete=makeCard('reported_complete','activity');
        staged.append(sent,ready,waiting,needed,returned,complete);
        groupCardStages(staged,'activity');
        verify([...staged.children].map(el=>el.dataset.stage).join(',')==='send,review-return,waiting,invite-sent,ready,completed','Shared lifecycle sections in priority order');
        verify(staged.firstElementChild.querySelector('h3').textContent==='Share Names via FamilySearch (1 Card)'&&staged.firstElementChild.querySelector('.name-card')===needed,'Heading and original card retained');
        verify(staged.querySelectorAll('.name-card').length===6&&staged.querySelectorAll('.ordinance-stage-title').length===6,'Every card appears once; empty stages omitted');
        const plaque=staged.querySelector('.ordinance-stage-title'), plaqueStyle=getComputedStyle(plaque);
        verify(!plaque.classList.contains('standard-panel-title')&&plaqueStyle.borderTopWidth==='1px'&&plaqueStyle.borderTopColor==='rgb(181, 155, 115)'&&parseFloat(plaqueStyle.borderTopLeftRadius)>0&&plaqueStyle.backgroundImage.includes('linear-gradient')&&plaqueStyle.boxShadow==='none'&&plaqueStyle.fontWeight==='550'&&plaqueStyle.textAlign==='center','Stage title uses centered serif type with a thin rounded outline, pale blue fill and no shadow');
        const sampleMain=document.createElement('div'); sampleMain.className='trade-page-heading';
        const mainTitle=document.createElement('h2'); mainTitle.className='standard-panel-title'; mainTitle.textContent='Family Name Trade';
        sampleMain.append(mainTitle); document.body.append(sampleMain);
        const mainStyle=getComputedStyle(mainTitle);
        verify(mainStyle.fontWeight==='550'&&parseFloat(mainStyle.fontSize)>parseFloat(plaqueStyle.fontSize) ,'Main title and subheading have the same moderate weight and distinct sizes: '+JSON.stringify({mainWeight:mainStyle.fontWeight,mainSize:mainStyle.fontSize,subWeight:plaqueStyle.fontWeight,subSize:plaqueStyle.fontSize}));
        sampleMain.remove();
        const plaqueBox=plaque.getBoundingClientRect();
        const titleRange=document.createRange(); titleRange.selectNodeContents(plaque);
        const titleBox=titleRange.getBoundingClientRect();
        const rootFont=parseFloat(getComputedStyle(document.documentElement).fontSize);
        // Scalloped decorative pseudo-elements may extend beyond the content box.
        // Measure the text itself, not scrollWidth (which includes that decoration).
        verify(parseFloat(plaqueStyle.fontSize)>=1.35*rootFont-.25&&Math.abs(plaqueBox.width-320)<.5&&titleBox.left>=plaqueBox.left-1&&titleBox.right<=plaqueBox.right+1,
          'Prominent title fits a narrow mobile group: '+JSON.stringify({font:plaqueStyle.fontSize,rootFont,width:plaqueBox.width,textWidth:titleBox.width,left:titleBox.left-plaqueBox.left,right:plaqueBox.right-titleBox.right}));
        const centerGrid=staged.firstElementChild.querySelector('.name-card-grid');
        const gridRect=centerGrid.getBoundingClientRect(), cardRect=needed.getBoundingClientRect();
        verify(getComputedStyle(centerGrid).justifyContent==='center'&&Math.abs((gridRect.left+gridRect.right-cardRect.left-cardRect.right)/2)<1,'A single card is centered under its heading');
        verify(parseFloat(getComputedStyle(staged.firstElementChild).borderTopWidth)>0,'Stages are visually separated');
        const wide=document.createElement('div');wide.style.width='900px';$('ordinances').append(wide);
        const leftCard=makeCard('available','activity'), rightCard=makeCard('available','activity');
        wide.append(leftCard,rightCard);groupCardStages(wide,'activity');
        verify(wide.querySelector('.ordinance-stage-title').textContent==='Awaiting Volunteers (2 Cards)','Plural section count says Cards');
        const wideGrid=wide.querySelector('.name-card-grid').getBoundingClientRect(), leftRect=leftCard.getBoundingClientRect(), rightRect=rightCard.getBoundingClientRect();
        verify(Math.abs(leftRect.width-rightRect.width)<1&&Math.abs((wideGrid.left+wideGrid.right-Math.min(leftRect.left,rightRect.left)-Math.max(leftRect.right,rightRect.right))/2)<1,'Two equal-width cards form a centered row');
        const accepted=document.createElement('div'); accepted.style.width='320px'; $('ordinances').append(accepted);
        const doNow=makeCard('invitation_sent','service'), doLater=makeCard('awaiting_invitation','service');
        accepted.append(doLater,makeCard('ready_to_perform','service'),doNow);
        groupAcceptedCards(accepted,[complete]);
        verify([...accepted.querySelectorAll('.ordinance-stage')].map(el=>el.dataset.stage).join(',')==='accept,ready,invite-wait','Accepted lifecycle sections in priority order');
        const readyHeading=accepted.querySelector('[data-stage="ready"] h3');
        verify(readyHeading.textContent==='Ordinances Ready to Perform (1 Card)'&&cardStatus('ready','service').lastElementChild.textContent==='Ordinance is Ready','Ready heading is plural and the individual card status remains unchanged');
        verify(cardStatus('ready','activity').lastElementChild.textContent==='Volunteer Ready','Sharer status remains Volunteer Ready');
        verify(getComputedStyle(readyHeading).fontFamily===plaqueStyle.fontFamily&&getComputedStyle(readyHeading).fontSize===plaqueStyle.fontSize&&getComputedStyle(readyHeading).fontWeight===plaqueStyle.fontWeight,'Ready heading matches the other section headings');
        verify(accepted.querySelector('.completed-cards').open&&accepted.querySelector('.completed-cards .name-card')===complete,'Completed archive opens automatically');
        verify(complete.classList.contains('completed-celebration')&&getComputedStyle(complete).animationName==='completion-celebration','Newly displayed completed card has a gentle pulse');
        const archive=accepted.querySelector('.completed-cards > summary');
        verify(archive.firstChild.textContent==='Completed Family Name Cards (1 Card)','Completed count uses singular Card');
        const archiveStyle=getComputedStyle(archive);
        verify(archiveStyle.borderTopWidth==='1px'&&archiveStyle.borderTopColor===plaqueStyle.borderTopColor&&archiveStyle.borderTopLeftRadius===plaqueStyle.borderTopLeftRadius&&archiveStyle.backgroundImage===plaqueStyle.backgroundImage&&archiveStyle.boxShadow==='none'&&archiveStyle.textAlign==='center'&&archiveStyle.fontWeight==='550'&&archiveStyle.fontFamily===plaqueStyle.fontFamily&&archiveStyle.fontSize===plaqueStyle.fontSize&&Math.abs(archive.getBoundingClientRect().width-plaqueBox.width)<1,'Completed section uses matching outlined serif heading');
        const unreadCompleted=document.createElement('span');unreadCompleted.className='card-chat-badge';complete.append(unreadCompleted);
        syncCompletedBadge(accepted.querySelector('.completed-cards'));
        const closeCompleted=accepted.querySelector('.completed-close');
        verify(visible(closeCompleted)&&closeCompleted.getAttribute('aria-label')==='Close Completed Family Name Cards','Close X is visible for the expanded archive');
        closeCompleted.click();
        verify(!accepted.querySelector('.completed-cards').open&&document.activeElement===archive,'X collapses archive and restores heading focus');
        verify(visible(accepted.querySelector('.completed-unread')),'Unread badge remains visible on the collapsed completed heading');
        archive.click();
        verify(accepted.querySelector('.completed-cards').open,'Completed heading still reopens its archive');
        await tick();
        closeCompleted.click();
        await tick();
        const same=makeCard('reported_complete','service');same.dataset.cardId=complete.dataset.cardId;
        const refreshed=document.createElement('div');$('ordinances').append(refreshed);
        groupAcceptedCards(refreshed,[same]);
        verify(!refreshed.querySelector('.completed-cards').open&&!same.classList.contains('completed-celebration'),'Closing remains respected on same-card refresh');
        const newDone=makeCard('reported_complete','service');
        const next=document.createElement('div');$('ordinances').append(next);
        groupAcceptedCards(next,[same,newDone]);
        verify(next.querySelector('.completed-cards').open&&newDone.classList.contains('completed-celebration')&&!same.classList.contains('completed-celebration'),'New completion reopens and celebrates only the new card');
        verify(next.querySelector('.completed-cards > summary').firstChild.textContent==='Completed Family Name Cards (2 Cards)','Completed count uses plural Cards');
        const sharedArchive=staged.querySelector('.completed-cards');
        verify(sharedArchive.open&&visible(sharedArchive.querySelector('.completed-close')),'Shared Cards also automatically opens completed cards');
        done({passed:true});
      })().catch(error=>done({passed:false,error:String(error)}));
      </script></body></html>"""


def check_chat_badge_fixture(driver, fixture_url):
    driver.get(fixture_url)
    result = driver.execute_async_script("""
      const done=arguments[0];
      let checks=0;
      const wait=()=>{
        const result=document.documentElement.dataset.qaResult;
        if(result)done(JSON.parse(result));
        else if(++checks>100)done({passed:false,error:'Fixture did not finish'});
        else setTimeout(wait,50);
      };
      wait();
    """)
    assert result["passed"], result
    print("PASS chat badge CSS, card/list synchronization, read clearance, account cleanup clear FamilySearch handoff and grouped card stages", flush=True)

def serve_search_fixture(source):
    styles = "\n".join(re.findall(r"<style\b[^>]*>.*?</style>", source, re.S))
    start = source.index('<section id="serve-search-panel"')
    panel = source[start:source.index("</section>", start)+len("</section>")]
    segments = [
        ("let serveMode = '';", "async function pickServeCard("),
        ("function beginServeSearch()", "$('serve-own-cards-link').onclick"),
        ("$('serve-ward-choice').onchange", "$('listrefresh').onclick"),
    ]
    functions = "\n".join(source[source.index(a):source.index(b)] for a,b in segments)
    return """<!doctype html><html><head><meta charset="utf-8"><base href="../"><link rel="stylesheet" href="../temple-share-theme.css">""" + styles + """</head><body>
      <main id="main-content"><section id="workflow">
        <div id="serve-filters">
        <button id="serve-private-offers">Private</button>
        <div class="ts-serve-choices"><section><label for="serve-ward-choice">Choose a Ward</label><select id="serve-ward-choice"><option value="">Choose</option><option value="w" selected>Fictional Ward</option></select><button id="serve-own-ward">Ward</button></section><button id="serve-stake-ward">Stake</button></div>
        """ + panel + """
        <div id="serve-results-heading" hidden><h3>Cards Available to Accept</h3></div>
        <p id="serve-no-matches" hidden><span id="serve-result-message"></span><span id="serve-own-cards-guidance"></span></p>
        <p id="serve-load-error" hidden></p><button id="listrefresh" hidden>Refresh</button>
        </div><div id="ordinances" hidden>
        <article id="ward-match" class="cardline" data-serve-id="w1" data-ward-id="w" data-sharing-scope="ward" data-own-ward="true" data-ordinance-type="Initiatory"><h3>Fictional Smith Ward</h3></article>
        <article id="stake-match" class="cardline" data-serve-id="s1" data-ward-id="z" data-sharing-scope="stake" data-own-ward="false" data-ordinance-type="Endowment"><h3>Fictional Smith Stake</h3></article>
        <article id="other-ward" class="cardline" data-serve-id="w2" data-ward-id="z" data-sharing-scope="ward" data-own-ward="false" data-ordinance-type="Initiatory"><h3>Fictional Smith Other Ward</h3></article>
        <article id="private-match" class="cardline" data-serve-id="p1" data-direct-offer="true" data-sharing-scope="stake" data-ordinance-type="Initiatory"><h3>Fictional Smith Private</h3></article>
        <article id="nonmatch" class="cardline" data-serve-id="s2" data-sharing-scope="stake" data-ordinance-type="Initiatory"><h3>Fictional Jones</h3></article>
        </div><p id="ordinance-pilot-note" hidden></p><p id="ordinance-announcement"></p></section></main>
        <script>
        const $=id=>document.getElementById(id);
        let user={id:'fictional'}, recovering=false, page='serve', accountSignOutPending=false, privateOfferLoad=0;
        function cancelConfirmations(){} function showPrivateOfferCount(){} function acknowledgePrivateOffers(){}
        """ + functions + """
        setServeChoicesLoading(true);renderServeResults();
        </script></body></html>"""


def check_serve_search_fixture(driver, path, server):
    from selenium.webdriver.common.by import By
    for width in (1080,390):
        frame = path / f"serve-search-{width}.html"
        frame.write_text(f'<iframe width="{width}" height="840" src="serve-search-fixture.html"></iframe>')
        driver.get(f"http://127.0.0.1:{server.server_port}/{frame.relative_to(root)}")
        driver.switch_to.frame(0)
        field = driver.find_element(By.ID,"serve-name")
        assert field.is_displayed() and field.is_enabled(), "Name entry is visible even while the card list loads"
        assert driver.execute_script("const choices=document.querySelector('.ts-serve-choices'), search=document.querySelector('#serve-search-panel'), privateOffer=document.querySelector('#serve-private-offers');return privateOffer.getBoundingClientRect().bottom<=choices.getBoundingClientRect().top+1 && choices.getBoundingClientRect().bottom<=search.getBoundingClientRect().top+1;"), "Private offers, random choices, then search"
        assert not driver.find_element(By.ID,"ordinances").is_displayed(), "No automatic card population"
        field.send_keys("Smith")
        driver.execute_script("updateServeChoices(); renderServeResults();")
        assert field.get_attribute("value") == "Smith", "Keep the typed name during loading"
        assert driver.find_element(By.ID,"ward-match").is_displayed() and driver.find_element(By.ID,"stake-match").is_displayed()
        assert not driver.find_element(By.ID,"other-ward").is_displayed() and not driver.find_element(By.ID,"private-match").is_displayed() and not driver.find_element(By.ID,"nonmatch").is_displayed()
        assert driver.execute_script("const s=document.querySelector('#serve-name');return s.getBoundingClientRect().right<=innerWidth && s.getBoundingClientRect().width>100;")
        driver.execute_script("const el=document.getElementById('serve-search-scope');el.value='private';el.dispatchEvent(new Event('change'));")
        assert driver.find_element(By.ID,"private-match").is_displayed() and not driver.find_element(By.ID,"stake-match").is_displayed()
        driver.find_element(By.ID,"serve-all").click()
        assert field.get_attribute("value")=="" and field.is_displayed() and not driver.find_element(By.ID,"ordinances").is_displayed()
        field.send_keys("Jones")
        driver.find_element(By.ID,"serve-search-toggle").click()
        assert driver.find_element(By.ID,"nonmatch").is_displayed() and not driver.find_element(By.ID,"ward-match").is_displayed()
        driver.switch_to.default_content()
    print("PASS visible family-name search, loading, scope isolation, clear and submit at desktop and mobile widths", flush=True)


cutoffs = []
with tempfile.TemporaryDirectory(dir=pilot) as tmp:
    path = Path(tmp)
    chat_fixture = path / "chat-badge-fixture.html"
    chat_fixture.write_text(chat_badge_fixture(pilot_html), encoding="utf-8")
    (path / "serve-search-fixture.html").write_text(serve_search_fixture(pilot_html), encoding="utf-8")
    server = ThreadingHTTPServer(("127.0.0.1", 0), partial(SimpleHTTPRequestHandler, directory=str(root)))
    Thread(target=server.serve_forever, daemon=True).start()
    for browser in ("Chrome", "Firefox"):
        options = getattr(webdriver, browser + "Options")()
        options.add_argument("-headless" if browser == "Firefox" else "--headless=new")
        with getattr(webdriver, browser)(options=options) as driver:
            check_serve_search_fixture(driver, path, server)
            check_chat_badge_fixture(driver, f"http://127.0.0.1:{server.server_port}/{chat_fixture.relative_to(root)}")
            for old, page in [(False, html), (True, legacy)]:
                # Preserve relative asset paths, with a fixed viewport independent of OS chrome.
                # Separate fixture URLs; caching must not reuse the modern page for legacy QA.
                fixture = f"home-{old}.html"
                (path / fixture).write_text(page.replace("<head>", '<head><base href="../">', 1))
                for width, height in [(1363, 1100), (1440, 900), (1536, 864), (1366, 768), (1280, 800), (1363, 936), (1280, 720), (920, 760), (390, 844)]:
                    frame = path / f"{width}-{height}-{old}.html"
                    frame.write_text(f'<iframe width="{width}" height="{height}" src="{fixture}"></iframe>')
                    driver.get(f"http://127.0.0.1:{server.server_port}/{frame.relative_to(root)}")
                    driver.switch_to.frame(0)
                    driver.execute_async_script("document.fonts.ready.then(arguments[0].bind(null, true))")
                    font_loaded = driver.execute_async_script("""
                      const done=arguments[0];
                      document.fonts.load('700 20px "Cormorant Garamond"', 'Paul Bunyan').then(
                        faces=>done(faces.length>0&&faces.every(face=>face.status==='loaded')),()=>done(false));
                    """)
                    assert font_loaded, "Bundled family name font did not load"
                    serve_ok = driver.execute_script("""
                      const sequence=['#private-offers-banner','.ts-serve-choices','#serve-search-panel','#serve-results-heading'].map(sel=>document.querySelector(sel));
                      if (!sequence.every((el,index)=>index===0 || (sequence[index-1].compareDocumentPosition(el)&Node.DOCUMENT_POSITION_FOLLOWING))) return false;
                      const choices=document.querySelector('.ts-serve-choices').cloneNode(true);
                      document.body.append(choices);
                      const cards=[...choices.children];
                      const buttons=cards.map(c=>c.querySelector('.action').getBoundingClientRect());
                      const rem=parseFloat(getComputedStyle(document.documentElement).fontSize);
                      const ok=cards.length===2 && cards.every(c=>{
                        const icon=c.querySelector('.ts-card-icon').getBoundingClientRect();
                        const title=c.querySelector('h3').getBoundingClientRect();
                        const p=c.querySelector('p');
                        return icon.height>0 && icon.bottom<title.top &&
                          Math.abs(icon.left+icon.width/2-title.left-title.width/2)<1 &&
                          parseFloat(getComputedStyle(p).fontSize)>=1.24*rem &&
                          c.scrollWidth<=c.clientWidth+1 && p.scrollWidth<=p.clientWidth+1;
                      });
                      choices.remove();
                      return ok && (innerWidth<920 || Math.abs(buttons[0].bottom-buttons[1].bottom)<1);
                    """)
                    assert serve_ok, (browser, old, width, "Serve card layout")
                    trade_ok = driver.execute_script("""
                      const grid=document.querySelector('.trade-choices').cloneNode(true);
                      document.body.append(grid);
                      const rem=parseFloat(getComputedStyle(document.documentElement).fontSize);
                      const expected=1.2*Math.max(1.08*rem,Math.min(innerWidth*.0135,1.2*rem));
                      const descriptions=[...grid.querySelectorAll('.ts-card > div > p')];
                      const ok=descriptions.length===2 && descriptions.every(p=>
                        Math.abs(parseFloat(getComputedStyle(p).fontSize)-expected)<.1 &&
                        p.scrollWidth<=p.clientWidth+1);
                      grid.remove();
                      return ok;
                    """)
                    assert trade_ok, (browser, old, width, "Trade descriptions 20% larger")
                    m = driver.execute_script(measure)
                    if not old:
                        rhythm = driver.execute_script("""
                          const q=s=>document.querySelector(s), css=s=>getComputedStyle(q(s));
                          const nodes=['#workflow','#shareform','#workflow-list-header','#ordinances','#serve-filters','#share-ward-choice','#addgroup'].map(q);
                          const previous=nodes.map(e=>e.hidden);
                          nodes.forEach((e,i)=>e.hidden=i>=2&&i<=7);
                          const rem=parseFloat(getComputedStyle(document.documentElement).fontSize);
                          const section=(innerWidth<=608?1:1.4)*rem;
                          const title=innerWidth<=608?20:25;
                          const actions=q('#addgroup').parentElement;
                          const empty=['#batchlist','#duplicatewarning','#batchhint','#localstatus'].map(s=>parseFloat(css(s).marginTop)+parseFloat(css(s).marginBottom));
                          const hiddenGap=parseFloat(getComputedStyle(actions).marginTop);
                          q('#addgroup').hidden=false;
                          const visibleGap=parseFloat(getComputedStyle(actions).marginTop);
                          q('#addgroup').hidden=true;
                          const note=q('#method').getBoundingClientRect(), publish=q('#publish').parentElement.getBoundingClientRect();
                          const titleBox=q('#share-title').getBoundingClientRect(), instructions=q('.share-instructions').getBoundingClientRect();
                          const result={section,title,empty,hiddenGap,visibleGap,publishGap:publish.top-note.bottom,titleGap:instructions.top-titleBox.bottom,
                            other:[parseFloat(css('.trade-management').marginBottom),parseFloat(css('.trade-choices').gap),parseFloat(css('#settings-layout').gap),parseFloat(css('#chat-alert-list').gap),parseFloat(css('#login .login-account-request').paddingBottom)],
                            headingGap:parseFloat(css('#name-fields .name-field-header').marginBottom),rem};
                          nodes.forEach((e,i)=>e.hidden=previous[i]);
                          return result;
                        """)
                        assert all(abs(g)<=.1 for g in rhythm["empty"]) and abs(rhythm["hiddenGap"])<=.1, rhythm
                        assert abs(rhythm["visibleGap"]-rhythm["section"])<=.2 and abs(rhythm["titleGap"]-rhythm["title"])<=1, rhythm
                        assert all(abs(g-rhythm["section"])<=.2 for g in rhythm["other"]), rhythm
                        assert abs(rhythm["headingGap"]-.5*rhythm["rem"])<=.2 and rhythm["publishGap"]<=rhythm["section"]+2, rhythm
                    if not old:
                        setup_start = pilot_html.index("let cleanupRequest = 0;")
                        setup_end = pilot_html.index("document.addEventListener('visibilitychange', () => {", setup_start)
                        # Execute the real cleanup setup in a disconnected browser fixture.
                        driver.execute_script("""
                          const $=id=>document.getElementById(id), page='settings', user={id:'fixture'}, accountSignOutPending=false;
                          const accountVersion=1, privateAccessVersion=1, cancelConfirmations=()=>{}, check=r=>r.data;
                          const db={rpc:async name=>{if(name!=='list_card_cleanup')throw Error('Mutation forbidden in this fixture');
                            return {data:[
                              {id:'mine',name:'Fictional own card',own:true,fictional:false,admin_scope:true,status:'draft',pdf_present:false},
                              {id:'marked',name:'Fictional scoped card',own:false,fictional:true,admin_scope:true,status:'reported_complete',pdf_present:false},
                              {id:'outside',name:'Fictional outside card',own:false,fictional:true,admin_scope:false,status:'draft',pdf_present:false}
                            ]};}};
                          const phoneAlerts={ensureLoaded:()=>{}}, recovering=false;
                        """+pilot_html[setup_start:setup_end])
                        cleanup_view=driver.execute_async_script("""
                          const done=arguments[0], q=s=>document.querySelector(s), pause=()=>new Promise(r=>setTimeout(r,40));
                          (async()=>{
                            const settings=q('#settings-layout'), saved=settings.hidden;settings.hidden=false;
                            const own=q('#settings-cleanup-group'), admin=q('#settings-admin-group'), test=q('#cleanup-admin-section'), adminHidden=admin.hidden;
                            own.querySelector('summary').click();await pause();
                            const mine=[...q('#cleanup-card-list').querySelectorAll('input')].map(x=>x.value);
                            const ownActions=!q('#cleanup-delete-unused').hidden&&q('#cleanup-delete-test').hidden;
                            admin.hidden=false;admin.querySelector('summary').click();test.querySelector('summary').click();await pause();
                            const scoped=[...q('#cleanup-card-list').querySelectorAll('input')].map(x=>x.value);
                            const adminActions=q('#cleanup-delete-unused').hidden&&!q('#cleanup-delete-test').hidden&&q('#cleanup-mark-options').hidden;
                            const located=q('#cleanup-admin-slot').contains(q('#cleanup-tools'))&&!own.open;
                            admin.querySelector('.settings-close-group').click();await pause();
                            const cleared=q('#cleanup-card-list').children.length===0&&!test.open;
                            admin.hidden=adminHidden;settings.hidden=saved;
                            done({mine,scoped,ownActions,adminActions,located,cleared});
                          })().catch(e=>done({error:String(e)}));
                        """)
                        assert cleanup_view == {"mine":["mine"],"scoped":["marked"],"ownActions":True,"adminActions":True,"located":True,"cleared":True}, cleanup_view
                        clarity = driver.execute_script("""
                          const q=s=>document.querySelector(s), cs=s=>getComputedStyle(q(s)), rem=parseFloat(getComputedStyle(document.documentElement).fontSize);
                          const settings=q('#settings-layout'), wasHidden=settings.hidden;settings.hidden=false;
                          const groups=[...settings.querySelectorAll(':scope > .settings-group')], closes=[];
                          for (const group of groups) {
                            const wasOpen=group.open, wasGroupHidden=group.hidden;
                            group.hidden=false;group.open=false;group.querySelector('summary').click();
                            const opened=group.open;
                            group.querySelector('.settings-close-group').click();
                            closes.push(opened&&!group.open);
                            group.open=wasOpen;group.hidden=wasGroupHidden;
                          }
                          settings.hidden=wasHidden;
                          return {
                            rem, closes, retry:q('#membership-retry-row').hidden,
                            review:q('#revoked-assignments-section').hidden,
                            pending:q('#pending-membership-title').textContent,
                            alerts:q('#settings-alerts-group .settings-group-description').textContent,
                            duplicate:q('#phone-alerts').textContent.includes('Choose alerts for this device.'),
                            ward:q('#serve-own-ward').textContent,stake:q('#serve-stake-ward').textContent,
                            tradeSize:parseFloat(cs('.trade-page-heading > p').fontSize)/rem,
                            choiceSizes:[parseFloat(cs('.serve-choice-heading h3').fontSize)/rem,parseFloat(cs('.trade-choices h4').fontSize)/rem],
                            tradeButton:parseFloat(cs('#trade-exchange-section-toggle').minHeight)/rem,
                            alertSize:parseFloat(cs('#phone-alerts fieldset label').fontSize)/rem,
                            omitted:!q('#share-verified-ward')&&!q('#name-line-help')
                          };
                        """)
                        assert all(clarity["closes"]) and clarity["retry"] and clarity["review"] and clarity["omitted"], clarity
                        assert clarity["pending"]=="Pending Membership Requests" and clarity["alerts"]=="Choose alerts for this device" and not clarity["duplicate"], clarity
                        assert clarity["ward"]=="Find a Family Name Card" and clarity["stake"]=="Find a Stake Family Name Card", clarity
                        assert clarity["tradeSize"]>=1.687 and min(clarity["choiceSizes"])>=1.89 and clarity["tradeButton"]>=3.24 and clarity["alertSize"]>=1.14, clarity
                    plaque = driver.execute_script("""
                      const q=s=>document.querySelector(s), root=q('#workflow'), header=q('#workflow-list-header'), title=q('#listtitle'), refresh=q('#listrefresh'), grid=q('#ordinances');
                      const nodes=[root,header,refresh,grid,q('#shareform'),q('#serve-filters')], hidden=nodes.map(e=>e.hidden);
                      const oldClass=header.className, oldTitle=title.textContent;
                      root.hidden=header.hidden=refresh.hidden=grid.hidden=false;
                      q('#shareform').hidden=q('#serve-filters').hidden=true;
                      header.className='shared-list-header';
                      const stage=document.createElement('section');stage.className='ordinance-stage';grid.prepend(stage);
                      const result=[];
                      for(const name of ['My Shared Name Cards','My Accepted Name Cards']){
                        title.textContent=name;
                        const a=root.getBoundingClientRect(), b=header.getBoundingClientRect(), c=stage.getBoundingClientRect(), t=title.getBoundingClientRect(), r=refresh.getBoundingClientRect();
                        result.push({name,top:b.top-a.top,bottom:c.top-b.bottom,alignment:Math.abs((t.top+t.bottom-r.top-r.bottom)/2),horizontalOverflow:Math.max(0,b.left-t.left,t.right-b.right,b.left-r.left,r.right-b.right)});
                      }
                      stage.remove();header.className=oldClass;title.textContent=oldTitle;
                      nodes.forEach((e,i)=>e.hidden=hidden[i]);
                      return result;
                    """)
                    assert all(abs(p["top"]-p["bottom"])<=2 and p["alignment"]<=1 and p["horizontalOverflow"]<=1 for p in plaque), plaque
                    account = driver.execute_script("""
                      const login=document.querySelector('#login'), passkey=document.querySelector('#passkey-signin');
                      const wasHidden=login.hidden, passkeyHidden=passkey.hidden;
                      login.hidden=false; passkey.hidden=false;
                      const q=s=>login.querySelector(s), box=s=>q(s).getBoundingClientRect(), style=s=>getComputedStyle(q(s));
                      const result={
                        requestBeforeEmail:box('.login-account-request a').bottom<box('#email').top,
                        requestHeight:box('.login-account-request a').height, requestColor:style('.login-account-request a').color,
                        requestFill:style('.login-account-request a').backgroundImage,
                        requestInside:box('.login-account-request a').right<=innerWidth,
                        resetHeight:box('#reset').height, resetFill:style('#reset').backgroundImage, resetDecoration:style('#reset').textDecorationLine,
                        installAfterPasskey:box('[data-open-phone-install]').top>box('#use-passkey').bottom,
                        shadow:style('#login-title').filter,
                        typography:['.login-account-request h3','.login-signin-heading','.login-account-request .hint','.login-independence-notice'].map(s=>({family:style(s).fontFamily,size:parseFloat(style(s).fontSize),overflow:q(s).scrollWidth-q(s).clientWidth})),
                        bodyFamily:getComputedStyle(document.body).fontFamily,
                        rem:parseFloat(getComputedStyle(document.documentElement).fontSize),
                        redundantPrompt:!!login.querySelector('#login-guidance')
                      };
                      login.hidden=wasHidden;passkey.hidden=passkeyHidden;
                      return result;
                    """)
                    assert account["requestBeforeEmail"] and account["requestHeight"]>=44 and account["requestColor"]=="rgb(255, 255, 255)" and "linear-gradient" in account["requestFill"] and account["requestInside"], account
                    assert account["resetHeight"]>=44 and account["resetFill"]=="none" and "underline" in account["resetDecoration"] and account["installAfterPasskey"], account
                    assert account["shadow"]=="none" or account["shadow"].count("drop-shadow(")==1, account
                    assert not account["redundantPrompt"] and all("Optima" in t["family"] and t["overflow"]<=1 for t in account["typography"][:2]), account
                    assert all(t["family"]==account["bodyFamily"] and t["overflow"]<=1 for t in account["typography"][2:]), account
                    page_headings = driver.execute_script("""
                      return [...document.querySelectorAll('h1,h2,h3,h4,h5,h6')].filter(h=>!h.matches('.family-name-heading,.ordinance-only-heading')&&!h.closest('.name-card')).map(h=>({title:h.textContent.trim(),family:getComputedStyle(h).fontFamily}));
                    """)
                    assert page_headings and all("Optima" in x["family"] for x in page_headings), page_headings
                    assert all(t["size"]>=1.29*account["rem"] for t in account["typography"][:2]) and all(t["size"]>=account["rem"] for t in account["typography"][2:]), account
                    print(browser, old, width, height, m, flush=True)
                    assert m["rows"] == (1 if width >= 768 else 2)
                    assert m["slots"] == ["absolute"] * 4 and m["logo"] and m["fits"]
                    assert m["overflow"] <= 1 and m["fill"]
                    assert m["quoteColor"] == "rgb(255, 255, 255)" and m["attributionColor"] == "rgb(246, 214, 170)", m
                    assert m["quoteSize"] <= 17.7 and 12 <= m["attributionSize"] <= 15.3, m
                    assert not m["eyebrow"], m
                    heading = driver.execute_script("""
                      const title = document.querySelector('#trade-title');
                      const style = getComputedStyle(title);
                      return {weight:style.fontWeight, family:style.fontFamily, size:parseFloat(style.fontSize)};
                    """)
                    assert heading["weight"] == "550" and "Optima" in heading["family"], heading
                    sections = driver.execute_script("""
                      if(document.querySelector('#trade-manage-title')) throw Error('Removed My Trade Activity heading should stay absent');
                      const tradeTitle=document.querySelector('#trade-form > h3');
                      if(!tradeTitle.classList.contains('sr-only')||getComputedStyle(tradeTitle).clipPath==='none') throw Error('Duplicate trade heading should not be visible');
                      const selectors = ['#serve-results-heading > h3','#profile-title','#membership-title','#pending-membership-title'];
                      return selectors.map(sel=>{
                        const el=document.querySelector(sel), s=getComputedStyle(el);
                        return {sel, outline:s.borderTopWidth, color:s.borderTopColor, radius:s.borderTopLeftRadius, fill:s.backgroundImage, bg:s.backgroundColor, shadow:s.boxShadow, weight:s.fontWeight, family:s.fontFamily, fontSize:parseFloat(s.fontSize), scallop:getComputedStyle(el,'::before').content};
                      });
                    """)
                    # Check a real rendered stage at each viewport, including the longest label on mobile.
                    stage_layout = driver.execute_script("""
                      const root=document.createElement('div'); root.id='ordinances';
                      root.style.cssText='width:calc(100% - 2rem);max-width:75rem;margin:auto';
                      const stage=document.createElement('section'); stage.className='ordinance-stage';
                      const title=document.createElement('h3'); title.className='ordinance-stage-title';
                      title.textContent='Awaiting FamilySearch Invitation (2 Cards)';
                      stage.append(title); root.append(stage); document.body.append(root);
                      const range=document.createRange();range.selectNodeContents(title);
                      const dims={width:title.getBoundingClientRect().width,parent:stage.getBoundingClientRect().width,lines:range.getClientRects().length,font:getComputedStyle(title).fontSize};
                      title.textContent='Ordinances Ready to Perform (3 Cards)';
                      range.selectNodeContents(title); dims.readyLines=range.getClientRects().length;
                      const completed=document.createElement('details'); completed.className='completed-cards';
                      const summary=document.createElement('summary'); summary.textContent='Completed Family Name Cards (2 Cards)';
                      completed.append(summary); root.append(completed);
                      range.selectNodeContents(summary); dims.completedLines=range.getClientRects().length;
                      completed.open=true; range.selectNodeContents(summary); dims.completedOpenLines=range.getClientRects().length;
                      dims.names=[];
                      for (const [classes,tag] of [['cardline name-card','h3'],['cardline name-card compact-name-card simplified-ordinance-card','h3'],['cardline name-card batch-name-card','h3'],['cardline name-card compact-name-card simplified-ordinance-card','h4']]) {
                        const card=document.createElement('article');card.className=classes;
                        const name=document.createElement(tag);name.textContent='Fictional family name';
                        const label=document.createElement('p');label.className='ordinance-label';label.textContent='Endowment';label.style.fontFamily='var(--sans)';
                        card.append(name,label);root.append(card);
                        const style=getComputedStyle(name);dims.names.push({family:style.fontFamily,weight:style.fontWeight,ordinance:getComputedStyle(label).fontFamily});
                      }
                      const layoutCard=document.createElement('article');
                      layoutCard.className='cardline name-card compact-name-card simplified-ordinance-card';
                      layoutCard.style.width='300px';
                      layoutCard.innerHTML='<h3>Paul Bunyan</h3><p class="ordinance-label">Endowment</p><p class="card-context card-partner"><strong>Shared by Hope Shines</strong><span class="card-partner-ward">Fremont Hills Ward</span></p><div class="card-footer"><div class="card-secondary-actions"><details><summary>Chat</summary></details><details class="card-more"><summary>Card Details</summary></details></div><button class="name-card-action">Share Name via FamilySearch</button></div>';
                      root.append(layoutCard);
                      const footer=layoutCard.querySelector('.card-footer');
                      dims.cardLayout={gap:parseFloat(getComputedStyle(layoutCard).gap), compact:matchMedia('(min-width:44rem) and (pointer:fine)').matches,heights:[...footer.querySelectorAll('summary,button')].map(el=>el.getBoundingClientRect().height)};
                      root.remove();return dims;
                    """)
                    assert abs(stage_layout["width"] - stage_layout["parent"]) < 1 and stage_layout["lines"] == stage_layout["readyLines"] == stage_layout["completedLines"] == stage_layout["completedOpenLines"] == 1, stage_layout
                    layout = stage_layout["cardLayout"]
                    assert layout["gap"] >= 9, layout
                    assert all(h >= (38 if layout["compact"] else 44) - 0.5 for h in layout["heights"]), layout
                    if layout["compact"]:
                        assert all(h <= 42 for h in layout["heights"]), layout
                    assert all("Cormorant Garamond" in n["family"] and n["weight"] == "700" and "Cormorant Garamond" not in n["ordinance"] for n in stage_layout["names"]), stage_layout["names"]
                    for section in sections:
                        assert section["outline"] == "1px" and section["color"] == "rgb(181, 155, 115)" and section["radius"] != "0px", section
                        assert "linear-gradient" in section["fill"] and section["shadow"] == "none", section
                        assert section["weight"] == "550" and "Optima" in section["family"] and section["fontSize"] < heading["size"] and section["scallop"] == "none", section
                    expected = driver.execute_script("""
                      const rem = parseFloat(getComputedStyle(document.documentElement).fontSize);
                      return Math.min(18.5*rem, Math.max(12.5*rem, innerWidth*.25))
                    """)
                    expected *= .765 if width >= 768 else 1
                    assert abs(m["lettering"] - expected) < 1
                    assert abs(m["markHeight"] - expected * 278 / 840) < 1
                    assert "temple-horizon-original.png" in m["horizon"] and m["art"] == "none"
                    assert m["horizon"].count("linear-gradient(") == 4, m
                    assert abs(m["mastheadPadding"][0]-m["mastheadPadding"][1]) < .2, m
                    if width >= 768:
                        assert min(m["mastheadPadding"]) >= 5, m
                    if old:
                        why = driver.find_element("css selector", ".ts-why > summary")
                        arrow = "return getComputedStyle(arguments[0], '::after').transform"
                        closed = driver.execute_script(arrow, why)
                        assert closed != "none" and why.size["width"] <= 305
                        driver.execute_script("arguments[0].click()", why)
                        assert driver.execute_script(arrow, why) != closed
                        assert driver.find_element("css selector", ".ts-why-content").is_displayed()
                        driver.execute_script("arguments[0].click()", why)
                        assert not driver.find_element("css selector", ".ts-why-content").is_displayed()
                        if width >= 768:
                            assert driver.execute_script("""
                              return [...document.querySelectorAll('nav button.navbtn')].every(b => {
                                const icon = b.querySelector('.ts-nav-icon').getBoundingClientRect();
                                const btn = b.getBoundingClientRect();
                                const label = b.querySelector('.ts-nav-label');
                                return Math.abs(icon.left+icon.width/2-btn.left-btn.width/2)<2 &&
                                  parseFloat(getComputedStyle(label).paddingTop)>=3 &&
                                  label.getBoundingClientRect().top >= icon.top+icon.height/2;
                              });
                            """)
                        assert m["png"] and m["photo"]
                    if width >= 768:
                        first, last, hero, share, trade = m["edges"]
                        assert max(abs(first[0]-hero[0]), abs(last[1]-hero[1]),
                                   abs(share[0]-hero[0]), abs(trade[1]-hero[1])) < 1, m
                    if width >= 920:
                        if not m["cards"] < m["why"] <= height:
                            cutoffs.append((browser, old, width, height, m["why"]))
                    if width in (1363, 390) and height in (1100, 844):
                        widths = driver.execute_script("""
                          const probe = document.createElement('div');
                          probe.style.cssText = 'position:fixed;left:-10000px;top:0;width:320px';
                          document.body.append(probe);
                          const types = ['Baptism and Confirmation','Baptism','Confirmation','Initiatory','Endowment','Sealing to Parents','Sealing to Spouse'];
                          const result = [], rem=parseFloat(getComputedStyle(document.documentElement).fontSize);
                          for (const probeWidth of [320, 240]) {
                            probe.style.width=probeWidth+'px';
                            for (const classes of ['cardline name-card','cardline name-card compact-name-card simplified-ordinance-card','cardline name-card compact-name-card simplified-ordinance-card accepted-name-card','cardline name-card compact-name-card simplified-ordinance-card completed-name-card','cardline name-card compact-name-card simplified-ordinance-card trade-preview','cardline name-card batch-name-card']) {
                              const card = document.createElement('article');
                              card.className = classes;
                              probe.append(card);
                              for (const type of types) {
                                const label = document.createElement('p');
                                label.className = 'ordinance-label';
                                label.style.cssText = 'border:2px solid purple;font-family:var(--sans);font-weight:500';
                                label.textContent = type;
                                card.append(label);
                                const b = label.getBoundingClientRect(), c = card.getBoundingClientRect(), st=getComputedStyle(label), cs=getComputedStyle(card);
                                const content=c.width-['paddingLeft','paddingRight','borderLeftWidth','borderRightWidth'].reduce((sum,k)=>sum+parseFloat(cs[k]),0);
                                result.push({classes,type,probeWidth,width:b.width,expected:Math.min(15.5*rem,content),center:Math.abs((b.left+b.right-c.left-c.right)/2),overflow:label.scrollWidth-label.clientWidth,height:b.height/rem,font:parseFloat(st.fontSize)/rem,paddingTop:parseFloat(st.paddingTop)/rem,paddingBottom:parseFloat(st.paddingBottom)/rem});
                              }
                              card.remove();
                            }
                          }
                          probe.remove();
                          return result;
                        """)
                        assert all(abs(o["width"]-o["expected"])<1 and o["center"]<1 and o["overflow"]<=1 and o["height"]>=2.39 and o["font"]>=1.049 and o["paddingTop"]>=.449 and o["paddingBottom"]>=.449 for o in widths), widths
                    if width >= 1000 and height == 1100:
                        spacing = driver.execute_script("""
                          const probe = document.createElement('div');
                          probe.style.cssText = 'position:fixed;left:-10000px;top:0;width:320px';
                          probe.id = 'ordinances';
                          document.body.append(probe);
                          const measurements = [];
                          for (const name of ['Paul Bunyan', 'A Very Long Fictional Family Name for Layout Testing']) {
                            const card = document.createElement('article');
                            card.className = 'cardline name-card compact-name-card simplified-ordinance-card accepted-name-card';
                            card.innerHTML = '<h3></h3><p class="ordinance-label">Endowment</p><p class="card-context card-partner"><strong>Shared by Hope Shines</strong><span class="card-partner-ward">Fremont Hills Ward</span></p>';
                            card.querySelector('h3').textContent = name;
                            probe.append(card);
                            const rect = node => { const r = document.createRange(); r.selectNodeContents(node); return r.getBoundingClientRect(); };
                            const heading = rect(card.querySelector('h3')), label = card.querySelector('.ordinance-label').getBoundingClientRect(), partner = rect(card.querySelector('strong')), boundary = card.getBoundingClientRect();
                            measurements.push({top:label.top-heading.bottom,bottom:partner.top-label.bottom,center:Math.abs((label.left+label.right-boundary.left-boundary.right)/2)});
                          }
                          probe.remove();
                          return measurements;
                        """)
                        assert all(o["top"]>=0 and o["bottom"]>=0 and o["center"]<1 for o in spacing), spacing
                        assert abs(spacing[0]["top"]-spacing[0]["bottom"]) <= 8, spacing
                    if height == 1100:
                        tall = m
                    if height == 936:
                        assert m["title"] == tall["title"] and m["intro"] == tall["intro"]

assert not cutoffs, cutoffs
