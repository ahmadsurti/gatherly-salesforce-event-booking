import { LightningElement } from 'lwc';
import QUIPS from '@salesforce/resourceUrl/GatherlyQuips';

/**
 * The "Did you know?" box on the event page: one illustration and one dry line, picked at random every time the page opens.
 * The pick is made once (so it does not reshuffle while someone books) and never repeats the picture shown last time.
 * Each picture can carry several lines; one is chosen at random. Pictures live in static resource GatherlyQuips.
 */
const QUIP_LIST = [
    { file: 'people-running-through-phone', lines: ['People are falling over themselves to use Gatherly. Mostly through the phone.', 'Is that a phone? Oh. Ok fine.'] },
    { file: 'person-laying-on-chair', lines: ['You might break your back.', 'Well, you can use a chair like that too.'] },
    { file: 'stack-of-three-chairs', lines: ['Three chairs having a very close conversation.'] },
    { file: 'fallen-chair', lines: ['The chair has left the meeting.', 'No... don\u2019t quit. Pay first.'] },
    { file: 'person-playing-chess-with-dog', lines: ['The dog is thinking three moves ahead. The human is not.', 'That dawg winning tho.'] },
    { file: 'people-in-a-queue', lines: ['Three people, one queue, no idea what it\u2019s for.'] },
    { file: 'woman-with-thumbs-up', lines: ['Compliments, delivered by four disembodied hands.'] },
    { file: 'person-with-sticky-notes', lines: ['Notes to self. Many, many notes to self.'] },
    { file: 'monitor-with-loads-of-sticky-notes', lines: ['Technically still a monitor.'] },
    { file: 'man-sleeping-on-pile-of-paper', lines: ['Found him. He\u2019s been here since the report.'] },
    { file: '5-people-looking-down', lines: ['You fell in the well. We\u2019re all looking.', 'Five people checking whether you\u2019ve booked yet.'] },
    { file: 'camera-person', lines: ['Someone will photograph you mid-bite. Look natural.', 'Smile. You\u2019re on camera.'] },
    { file: 'person-with-fan', lines: ['Weather forecast: sweaty. Event forecast: still on.'] },
    { file: 'laundry-basket-with-clothes', lines: ['The laundry can wait. It has been waiting since October.', 'So you don\u2019t do your laundry, duh?'] },
    { file: 'girl-by-tree', lines: ['She is more confident than the tree.'] },
    { file: 'girl-making-house-of-cards', lines: ['One sneeze away from a very quiet disaster.', 'You can live in a house of cards. It will fall.'] },
    { file: 'man-reading-book', lines: ['Eighty pages in and it\u2019s still the introduction.'] },
    { file: 'woman-doing-podcast', lines: ['Shush! She\u2019s recording. Please enjoy her opinions.', 'Every event has one person who \u201Cshould start a podcast\u201D.'] },
    { file: 'person-reading-with-robot-beside-them', lines: ['The robot offered to write this caption. We said no.', 'Is AI helpful? What\u2019s your take?'] },
    { file: 'person-carrying-a-big-dollar-bill', lines: ['Big money. Awkward to carry.'] },
    { file: 'people-discussing', lines: ['Everyone\u2019s nodding. Nobody\u2019s agreeing.'] },
    { file: 'people-putting-things-on-wall', lines: ['Moving things around the wall until it feels like progress.'] },
    { file: 'people-diving-in-pool-but-its-office', lines: ['Productive. Wet. Mostly wet.', 'So they are diving in a... ok.'] },
    { file: 'people-doing-work-on-roller-coaster', lines: ['Answering emails at full speed.', 'The work is fun. I guess.'] },
    { file: 'father-playing-with-child', lines: ['Airplane mode: engaged.', 'Did you talk to your dad recently?'] },
    { file: 'flowers', lines: ['Hi beautiful.', 'Here\u2019s some flowers for you, angel.', 'Hi bro. Love your shirt bro. Here some flowers bro. Love.'] }
];

const LAST_KEY = 'gatherly-last-quip';
const pick = (list) => list[Math.floor(Math.random() * list.length)];

const lastShown = () => {
    try {
        return window.sessionStorage.getItem(LAST_KEY);
    } catch (e) {
        return null; // storage can be blocked; we just may repeat a picture
    }
};

export default class GatherlyQuip extends LightningElement {
    quip;
    line = '';

    connectedCallback() {
        const last = lastShown();
        const choices = QUIP_LIST.filter((q) => q.file !== last);
        this.quip = pick(choices);
        this.line = pick(this.quip.lines);
        try {
            window.sessionStorage.setItem(LAST_KEY, this.quip.file);
        } catch (e) {
            // blocked storage: nothing to remember
        }
    }

    get src() {
        return `${QUIPS}/${this.quip.file}.webp`;
    }
}
